# SPEC 005 — Conversation flow: one-click conversations, typing during a response, full permissions

Status: CLOSED — scope commissioned by the owner during work (small change: spec without a session, operator's decisions below).
Depends on: SPEC 002, SPEC 004. Changes decision 1 of SPEC 002 (default permission mode).

## 1. TL;DR
A new conversation is started with a single click on "+", the user can type and send at any moment (including while the model is responding), and the Claude CLI has full permissions by default.

## 2. Abstract
Until now, a new conversation required a form, the composer was locked for the duration of a response, and the default `acceptEdits` mode denied, among others, WebFetch. The owner pointed out that in discussion mode (multiple models) blocking the user until the model finishes would make conversation impossible. So the user's message goes into the chat immediately; if the model is currently responding, the message waits in a queue and is delivered in the next turn.

## 3. Objective
**Goals:**
- G1. The "+" next to a project creates a conversation and opens it, without a form. The top "+ New conversation" creates a conversation in the project of the current (or most recently active) conversation. Model = the first enabled CLI.
- G2. A conversation without a title gets one from the first message (up to 60 characters).
- G3. The text field is never locked; Enter always sends. A message sent during a response appears in the chat immediately marked "waiting", and once the current turn ends the model receives all waiting messages together as the next turn.
- G4. Text typed during a response is not lost when the response finishes (broadcasts do not replace the text field, only the status bar with Stop).
- G5. Default project permission mode: `bypassPermissions`; existing projects switched to this mode. The mode remains editable per project.

**Out of scope:** delivering messages to the model during its turn (injecting into a running CLI process).

**Success criteria:**
- S1. A POST with only `project_id` creates a conversation and redirects to it.
- S2. A second message during a response does not create a job and has status `queued`; once the turn ends a new turn is created whose prompt is all the waiting messages.
- S3. In the "model is responding" state the text field has no `disabled` attribute.
- S4. A new project has `bypassPermissions`.

## 5. Functional Domain Changes
**Queue.** `ConversationTurn.start`, under the conversation lock: if the conversation has a `pending` response, it saves the user's message with status `queued` and does not create a turn. When finishing a turn, under the same lock, it saves the result, changes the waiting messages to `ok` and — if there were any — creates another `pending` response and enqueues a job. Turn prompt = all user messages since the model's previous response. After a server restart, `queued` messages revert to `ok` and will be included in the next turn's prompt.

**Stop and the queue.** Stop interrupts the current response; the waiting messages will be delivered afterwards (as in Claude Code).

## 7. Control Gates
- **Unit:** queue and prompt merging (S2), title from the first message, default mode (S4).
- **Integration:** single click (S1), `from` picks the project of the current conversation, turbo-stream response for a queued message without a new job, composer without `disabled` (S3).
- **E2E:** on a real `claude`: a message sent during a response appears immediately and gets a reply after the previous one finishes; WebFetch works in a project with the default mode.
- **Negative gate:** never two parallel turns in one conversation (lock in `start` and when finishing a turn).

## 9. Additional Information
**Change to SPEC 002 decision (1):** on 2026-11-29 the owner decided that the Claude CLI should have full permissions by default, with no restrictions, WebFetch included. The SPEC 002 negative gate "`bypassPermissions` is never the default value" is revoked.
**Risk:** in `bypassPermissions` mode the model can execute any command in the project directory and outside it — a deliberate decision by the owner for a local, single-user tool.
