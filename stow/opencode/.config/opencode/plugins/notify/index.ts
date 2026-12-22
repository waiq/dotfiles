/**
 * waiq.notify — fires desktop and tmux notifications automatically.
 *
 * Why this exists: the `notification` skill was reliably forgotten, because the
 * rule lived only in global AGENTS.md (read once at session start) while the
 * moments that need it happen many turns later. Mechanism beats memory.
 *
 * Two triggers:
 *   - a feedback tool (question/ask) is about to run -> "feedback needed"
 *   - a turn finishes                                -> "complete"
 *
 * A notification must never break the main task, so every outbound call is
 * fire-and-forget and every error is swallowed.
 *
 * OpenCode V2 plugin, server part. It deliberately does not import
 * `@opencode/plugin`: that package is only a typing helper, and the installed
 * dependency here is still the V1 `@opencode-ai/plugin`. The runtime needs
 * nothing but `{ id, setup }`.
 *
 * Verified against OpenCode 2.6.6:
 *   - `ctx.tool.hook("execute.before")` registers and fires; `event.tool` is
 *     the plain tool name, e.g. "shell".
 *   - `ctx.experimental.push.hook("send")` registers. Turn delivery is
 *     experimental and was not observed end to end.
 *   - Plugin `options` in opencode.json are NOT delivered: `ctx.options` is
 *     always `{}`, with both the string and the object form. Configuration is
 *     therefore read from the environment instead.
 *   - setup() runs once per location, so many instances exist. Hooks are
 *     per-location, so a session only triggers its own.
 *
 * Environment:
 *   OPENCODE_NOTIFY_DEBUG=1       trace setup and observed tool names
 *   OPENCODE_NOTIFY_NO_TURN=1     disable the completion notification
 *   OPENCODE_NOTIFY_TMUX=1        also send tmux-notify (see notify() for why it is off)
 *   OPENCODE_NOTIFY_TOOLS=a,b,c   override the feedback tool names
 *   OPENCODE_NOTIFY_LOG=<path>    trace destination
 */

import { spawn } from "node:child_process"
import { appendFile } from "node:fs/promises"
import { basename } from "node:path"

const HOME = process.env.HOME ?? ""
const TMUX_NOTIFY = `${HOME}/.local/bin/tmux-notify`

const DEFAULT_FEEDBACK_TOOLS = ["question", "ask", "ask_user", "askuser", "askUser"]
const DEFAULT_LOG = `${HOME}/.config/opencode/notify-plugin-tools.log`

function fire(command: string, args: string[]): void {
  try {
    const child = spawn(command, args, { stdio: "ignore", detached: true })
    child.on("error", () => {})
    child.unref()
  } catch {
    // a missing binary must never break the task
  }
}

/**
 * Desktop only by default, on purpose.
 *
 * `tmux-notify` derives its target from `tmux display-message`, which resolves
 * against the calling process. This plugin runs inside the OpenCode server,
 * whose TMUX context is whichever pane the server was launched from — not the
 * pane of the session that needs attention. Matching panes by working
 * directory does not disambiguate either: four panes commonly share one repo
 * path.
 *
 * So tmux navigation stays the agent's job, where `TMUX` resolves correctly
 * because the shell tool runs in the session's own pane. Set
 * OPENCODE_NOTIFY_TMUX=1 to send it from here anyway, accepting misrouting.
 */
function notify(title: string, body: string, brief: string, tmux: boolean): void {
  fire("notify-send", [title, body])
  if (tmux) fire(TMUX_NOTIFY, [brief])
}

export default {
  id: "waiq.notify",

  async setup(ctx: any) {
    const env = process.env
    const debug = env.OPENCODE_NOTIFY_DEBUG === "1"
    const notifyOnTurn = env.OPENCODE_NOTIFY_NO_TURN !== "1"
    const useTmux = env.OPENCODE_NOTIFY_TMUX === "1"
    const logPath = env.OPENCODE_NOTIFY_LOG || DEFAULT_LOG
    const feedbackTools = new Set(
      env.OPENCODE_NOTIFY_TOOLS
        ? env.OPENCODE_NOTIFY_TOOLS.split(",").map((name) => name.trim()).filter(Boolean)
        : DEFAULT_FEEDBACK_TOOLS,
    )

    const directory: string = ctx?.location?.directory ?? process.cwd()
    const project: string = basename(
      String(ctx?.location?.project?.canonical ?? directory),
    )

    const seenTools = new Set<string>()
    const trace = async (line: string) => {
      if (!debug) return
      try {
        await appendFile(logPath, `${new Date().toISOString()} [${project}] ${line}\n`)
      } catch {
        // tracing is best-effort
      }
    }

    await trace(`setup dir=${directory}`)

    // --- feedback needed -------------------------------------------------
    try {
      await ctx.tool.hook("execute.before", async (event: any) => {
        const tool = String(event?.tool ?? "")

        if (debug && tool && !seenTools.has(tool)) {
          seenTools.add(tool)
          await trace(`tool ${tool}`)
        }

        if (!feedbackTools.has(tool)) return

        notify(
          `🐶 Agent Feedback Needed: ${project}`,
          `Project: ${project}\nDirectory: ${directory}\nAction required: answer the prompt in the session.`,
          `${project}: feedback needed`,
          useTmux,
        )
      })
      await trace("hook tool.execute.before registered")
    } catch (error) {
      await trace(`hook tool.execute.before FAILED ${String(error)}`)
    }

    // --- run complete ----------------------------------------------------
    if (notifyOnTurn) {
      try {
        await ctx.experimental?.push?.hook?.("send", (event: any) => {
          if (event?.type !== "turn") return
          const outcome = String(event?.data?.outcome ?? "finished")
          const icon = outcome === "failed" ? "❌" : "✅"
          notify(
            `${icon} Agent Complete: ${project}`,
            `Project: ${project}\nDirectory: ${directory}\nOutcome: ${outcome}`,
            `${project}: turn ${outcome}`,
            useTmux,
          )
        })
        await trace("hook experimental.push.send registered")
      } catch (error) {
        await trace(`hook experimental.push.send FAILED ${String(error)}`)
      }
    }
  },
}
