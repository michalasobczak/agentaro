# SPEC 003 — Organizing groups, projects and conversations

Status: CLOSED (closed by the owner 2026-11-29, recommendations adopted).
Depends on: SPEC 002 (CLOSED).

## 1. TL;DR
The sidebar becomes a tool for organizing work: groups and projects can be collapsed, dragged and arranged in a persistent order, and groups, projects and conversations can be archived, restored and deleted.

## 2. Abstract
After SPEC 002 the sidebar shows all groups, projects and up to 8 conversations per project in a fixed alphabetical order. With a few groups and a dozen or so projects it becomes unreadable, and the only form of cleanup is permanently deleting a group or project from the management page. Conversations cannot be deleted at all. This spec adds collapsing, a manual order stored in the database, dragging (including moving a project to another group), archiving with restore, and deletion at every level.

## 3. Objective
**Goals:**
- G1. Collapsing and expanding groups and projects in the sidebar; the state survives a page reload and a server restart.
- G2. Dragging groups (group order) and projects (order within a group and moving to another group); the order is stored in the database and is the same in the sidebar and on the "Groups & projects" page.
- G3. Archiving and restoring groups, projects and conversations. Archived items disappear from the sidebar and lists, but nothing is deleted.
- G4. Permanent deletion of groups, projects and conversations, with a confirmation showing what will be deleted.
- G5. An "Archive" view with a list of archived items and restore / delete actions.

**Out of scope:**
- Manual sorting of conversations (conversations within a project are ordered by most recent activity).
- Renaming a conversation in place (inline rename) — [TO BE DETERMINED: add it here?].
- Markdown in responses, the "Stop" button, the order of tool blocks in a response — SPEC 004.
- Deleting CLI session files from `~/.claude` when deleting a conversation.

**Success criteria:**
- S1. A collapsed group/project stays collapsed after a page reload.
- S2. After dragging, the order in the database (`position`) matches the order on screen; after a reload the layout does not change.
- S3. Moving a project to another group changes its group in the database, and its conversations go with it.
- S4. An archived item does not appear in the sidebar or the list, it appears in the Archive; restoring it puts it back in its previous place in the order.
- S5. Deletion requires a confirmation with the number of projects/conversations being deleted; afterwards the records do not exist in the database.

## 4. Artefact Inventory
| Element | Status | Notes |
|---|---|---|
| `position` columns (groups, projects) | TO CREATE | migration assigning positions according to the current alphabetical order |
| `collapsed` columns (groups, projects) | TO CREATE | collapse state in the database, not in the browser |
| `archived_at` columns (groups, projects, conversations) | TO CREATE | |
| `last_activity_at` column (conversations) | TO CREATE | sorting conversations; updated on every message |
| Drag library | TO CREATE | SortableJS, downloaded into `vendor/javascript` (works without internet) |
| Stimulus controllers `collapse`, `sortable` | TO CREATE | |
| Endpoints: order, collapse, archive, restore, delete | TO CREATE / TO CHANGE | deletion of groups and projects exists, of conversations does not |
| Archive view | TO CREATE | |
| Sidebar, "Groups & projects" page | TO CHANGE | |

## 5. Functional Domain Changes
**Collapsing.** Clicking the arrow next to a group collapses/expands its projects; next to a project — its conversations. The change is immediate in the UI and saved in the background. A group or project containing the currently open conversation is shown expanded, regardless of the saved state (so that the active conversation is always visible).

**Order.** Groups and projects have a manual order. A new group goes to the end of the group list; a new project — to the end of its group. Dragging a group changes the order of groups. Dragging a project changes its order within the group or moves it to another group (dropping it within another group). After the drop, the UI sends the new order of the whole list; the server saves it in a single transaction. The sidebar and the "Groups & projects" page use the same order.

**Conversations.** Within a project, conversations are sorted from the most recently active. The sidebar shows the 8 newest and a "show all (N)" link leading to the project's conversation list.

**Archiving.** Every item (group, project, conversation) has an "Archive" action. Archiving a group hides it together with its contents, but does not change the archived state of the projects and conversations inside — restoring the group restores exactly what was visible before. An archived conversation cannot be continued until it is restored; an in-progress response blocks archiving the conversation (it must finish first).

**Deletion.** A "Delete" action at every level, with confirmation: group — "will delete N projects and M conversations", project — "will delete M conversations", conversation — "will delete the conversation and its messages". A conversation with a response in progress cannot be deleted. Deletion removes records from the application database; the project's working directory and CLI session files remain untouched.

**Archive.** A page with three sections (groups, projects, conversations) and "Restore" / "Delete permanently" actions. A link to the Archive in the sidebar next to "Groups & projects".

**Where the actions are.** In the sidebar: a "⋯" menu next to each group, project and conversation (Archive, Delete, and for a group/project also Edit). On the "Groups & projects" page: the same actions as links, plus drag handles.

## 6. Critical Path
1. Migration (`position`, `collapsed`, `archived_at`, `last_activity_at`) with backfilling of existing data; `active`/`archived` scopes, default order.
2. Archiving, restoring and deleting (including conversations) + Archive view + "⋯" menu.
3. Collapsing (`collapse` controller + persistence).
4. SortableJS in `vendor/javascript`, `sortable` controller, order endpoint, moving a project between groups.
5. List of all of a project's conversations + sorting by activity.

## 7. Control Gates
- **Unit:** `active`/`archived` scopes; saving the order in a transaction (list of IDs → positions 1..N); moving a project changes `group_id`; a new group/project gets the last position; updating `last_activity_at` on a message. Pass: all green.
- **Integration (request):** archiving hides the item from the sidebar and shows it in the Archive; restoring brings it back; deletion removes records in cascade; the order endpoint rejects IDs outside the given list; a conversation in the `pending` state cannot be archived or deleted. Pass: all green.
- **E2E (browser):** dragging a project to another group and reloading the page preserves the layout (S2, S3); collapsing a group and reloading preserves the state (S1). Pass: the scenario passes.
- **Manual:** the owner arranges their own groups and projects and confirms that the layout is convenient.
- **Negative gate:** no deletion without confirmation; deletion does not touch files on disk (project directory, `~/.claude`); the order endpoint does not allow moving a project to a nonexistent group.

## 8. Expected Outcome
The sidebar reflects the owner's work layout, can be collapsed down to what is current, and outdated things can be put away in the Archive instead of being deleted.
**Rollback:** each critical path step is a separate commit; the migration is reversible.

## 9. Additional Information
**Rejected alternatives:**
- Collapse state in `localStorage` — simpler, but lost with a different browser/data clearing; in the database it is persistent and unambiguous for a single user.
- Native HTML5 drag&drop without a library — more custom code, poor on touch and when moving between lists.
- SortableJS from a CDN — the application must work without internet; the library is downloaded into the repository.
- "Soft delete" instead of deletion — we already have archiving; deletion must be real.

**Risks:**
- Deleting a conversation whose job is just starting — mitigation: a lock for `pending` and a check in the job that the message still exists (the job already does this).

**Decisions (closed):**
1. A project can be dragged to another group — yes.
2. Conversations sorted by most recent activity, without manual dragging — yes.
3. Deletion everywhere, with confirmation — yes.
4. Collapse state in the database — yes.
5. Renaming a conversation from the "⋯" menu — yes (comes into scope).
6. A conversation's "most recent activity" = `updated_at`, which since SPEC 005 is refreshed on every message (`touch`); a separate `last_activity_at` column is unnecessary.
7. An archived conversation cannot be continued: instead of the text field there is a note and a "Restore" button.
