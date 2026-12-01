# SPEC 015 — Invite models into a conversation

Status: CLOSED — the owner closed it with the recommendations (2026-12-01). Asked for: inviting
more participants into a single-model chat, meaning other models are added to a running single-model conversation.
Depends on: SPEC 006 (CLI sessions per conversation), 009 (channels), 010, 013.

## 1. TL;DR
In a conversation with one model, an **Invite** button adds other CLIs, such as Codex or OpenCode.
The conversation becomes a channel without losing anything:
- the history stays;
- the current model keeps its CLI session (its memory);
- the invited models read the whole thread before they speak for the first time.

## 2. Abstract
Today the owner must decide at the start whether a conversation is single-model or a channel (`#`).
A conversation often starts with one model, and only later does the owner want a second opinion.
Today that means a new channel and copying the context by hand.

Channels already keep one CLI session per conversation and CLI. Each session records the last
message it has seen, and a new participant gets every unseen message on its first turn. So turning
a single conversation into a channel mostly means two things: set its mode, and create participants
from the current CLI plus the invited ones.

## 3. Objective
**Goals:**
- G1. **Invite button.** A single conversation's header gets "+ Invite" next to the CLI/model
  selector. It opens a small menu listing the enabled CLIs that are not the current one, with
  checkboxes. "Invite" adds the checked ones.
- G2. **Conversion.** The conversation becomes a channel.
  - The current CLI becomes the first participant, with the conversation's current model.
  - The invited CLIs follow, each with its default model.
  - The title, messages, pins and the current CLI's session stay unchanged.
  - A system note is added to the thread: "Codex, OpenCode joined — now a channel".
- G3. **Context for newcomers.** On its first turn an invited model gets the whole thread so far,
  including answers from the earlier single-model part. Those answers are labelled with the CLI and
  model that wrote them, as in channels today.
- G4. **Afterwards.** The page shows the channel view: participant bar, Analyze, commands and the
  live labels. More CLIs can be added from the participant bar, as in SPEC 009.
- G5. **Busy guard.** While an answer is being written, Invite is disabled ("wait for the answer or
  press Stop").

**Out of scope:**
- turning a channel back into a single-model conversation;
- two copies of the same CLI in one channel;
- other people (accounts).

**Success criteria:**
- S1. Take a single conversation with Claude, at least 2 turns long, and invite Codex. The next
  message runs as a channel race. Codex's answer shows it knows what was discussed earlier, and
  Claude resumes its existing session (same session id).
- S2. The thread, pins and title are the same before and after; the sidebar shows the conversation
  as a channel (`#`).
- S3. Invite is refused while an answer is pending. Existing tests pass, and new tests cover the
  conversion and the refusal.

## 4. Artefact Inventory
| Element | State | Notes |
|---|---|---|
| `Discussion.convert!(conversation, provider_keys)` | NEW | transaction: mode, participants, note |
| `InvitesController#create` (`POST /conversations/:id/invite`) | NEW | refuses when busy, archived or already a channel |
| `conversations/_invite.html.erb` | NEW | header menu with checkboxes |
| `conversations/show` header | TO CHANGE | renders the invite menu in single mode |
| Tests | NEW | conversion keeps sessions/messages/pins; busy refusal; flow |

## 5. Functional Domain Changes
`conversations.mode` can change from `single` to `channel`, but never back. No migration is needed.

## 6. Critical Path
1. `convert!` and its tests.
2. Controller, route and menu.
3. Real E2E: Claude conversation → invite Codex → ask "what did we talk about?".
4. Docs and commit.

## 7. Control Gates
- **Automated:** full suite plus the new tests.
- **Manual (S1):** the invited model refers to the earlier conversation; the current CLI's session id
  stays the same.
- **Negative gate:** pressing Invite during a pending answer changes nothing.

## 8. Expected Outcome
The owner can bring more models into any conversation at any point.
**Rollback:** revert the commit. Converted conversations stay channels and keep working.

## 9. Open questions (recommendations)
1. **One-way.** Recommended: yes. Removing participants down to one leaves a channel with one
   participant.
2. **The current CLI's model.** Recommended: keep the conversation's current model. The other
   option is the CLI's default model.
3. **Who answers first after inviting.** Recommended: the normal race, so whoever starts first
   speaks. The owner can `@mention` a newcomer to give it the floor.
