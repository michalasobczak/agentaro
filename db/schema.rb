# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_03_090000) do
  create_table "cli_providers", force: :cascade do |t|
    t.string "key"
    t.string "name"
    t.string "command"
    t.boolean "enabled"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "default_model"
    t.text "system_prompt"
    t.index ["key"], name: "index_cli_providers_on_key"
  end

  create_table "cli_sessions", force: :cascade do |t|
    t.integer "conversation_id", null: false
    t.string "provider_key", null: false
    t.string "session_id"
    t.integer "last_seen_message_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "draft_discarded", default: false, null: false
    t.string "instructions_digest"
    t.index ["conversation_id", "provider_key"], name: "index_cli_sessions_on_conversation_id_and_provider_key", unique: true
    t.index ["conversation_id"], name: "index_cli_sessions_on_conversation_id"
  end

  create_table "conversations", force: :cascade do |t|
    t.integer "project_id", null: false
    t.string "title"
    t.string "mode"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_key"
    t.datetime "archived_at"
    t.string "model"
    t.string "phase", default: "discussing", null: false
    t.integer "phase_message_id"
    t.string "phase_arg"
    t.index ["project_id"], name: "index_conversations_on_project_id"
  end

  create_table "groups", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "position"
    t.boolean "collapsed", default: false, null: false
    t.datetime "archived_at"
    t.index ["name"], name: "index_groups_on_name"
    t.index ["position"], name: "index_groups_on_position"
  end

  create_table "messages", force: :cascade do |t|
    t.integer "conversation_id", null: false
    t.string "role"
    t.string "author"
    t.text "content"
    t.string "provider"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "status", default: "ok", null: false
    t.string "model"
    t.string "kind"
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
  end

  create_table "participants", force: :cascade do |t|
    t.integer "conversation_id", null: false
    t.string "provider_key", null: false
    t.string "model"
    t.integer "position", default: 0, null: false
    t.string "state", default: "idle", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "muted", default: false, null: false
    t.integer "muted_since_id"
    t.text "hidden_ranges"
    t.index ["conversation_id", "provider_key"], name: "index_participants_on_conversation_id_and_provider_key", unique: true
    t.index ["conversation_id"], name: "index_participants_on_conversation_id"
  end

  create_table "pins", force: :cascade do |t|
    t.integer "conversation_id", null: false
    t.integer "message_id"
    t.integer "block_index", null: false
    t.text "content", null: false
    t.string "format", default: "markdown", null: false
    t.string "source", default: "", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["conversation_id"], name: "index_pins_on_conversation_id"
    t.index ["message_id", "block_index"], name: "index_pins_on_message_id_and_block_index", unique: true
    t.index ["message_id"], name: "index_pins_on_message_id"
  end

  create_table "projects", force: :cascade do |t|
    t.integer "group_id", null: false
    t.string "name"
    t.string "working_dir"
    t.text "shared_instructions"
    t.json "allowed_providers"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "permission_mode", default: "bypassPermissions", null: false
    t.integer "position"
    t.boolean "collapsed", default: false, null: false
    t.datetime "archived_at"
    t.json "cli_prompts", default: {}, null: false
    t.index ["group_id", "position"], name: "index_projects_on_group_id_and_position"
    t.index ["group_id"], name: "index_projects_on_group_id"
  end

  create_table "summary_paragraphs", force: :cascade do |t|
    t.integer "conversation_id", null: false
    t.text "content", null: false
    t.integer "first_message_id", null: false
    t.integer "last_message_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "level", default: 0, null: false
    t.integer "parent_id"
    t.datetime "started_at"
    t.datetime "ended_at"
    t.index ["conversation_id"], name: "index_summary_paragraphs_on_conversation_id"
    t.index ["parent_id"], name: "index_summary_paragraphs_on_parent_id"
  end

  create_table "tool_calls", force: :cascade do |t|
    t.integer "message_id", null: false
    t.string "name"
    t.json "arguments"
    t.string "status"
    t.text "result"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "call_id"
    t.index ["call_id"], name: "index_tool_calls_on_call_id"
    t.index ["message_id"], name: "index_tool_calls_on_message_id"
  end

  add_foreign_key "cli_sessions", "conversations"
  add_foreign_key "conversations", "projects"
  add_foreign_key "messages", "conversations"
  add_foreign_key "participants", "conversations"
  add_foreign_key "pins", "conversations"
  add_foreign_key "pins", "messages", on_delete: :nullify
  add_foreign_key "projects", "groups"
  add_foreign_key "summary_paragraphs", "conversations"
  add_foreign_key "tool_calls", "messages"
end
