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

ActiveRecord::Schema[8.1].define(version: 2026_12_29_110000) do
  create_table "action_text_rich_texts", force: :cascade do |t|
    t.string "name", null: false
    t.text "body"
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "bulk_tasks", force: :cascade do |t|
    t.integer "table_id", null: false
    t.integer "member_id", null: false
    t.string "kind", null: false
    t.string "state", default: "queued", null: false
    t.text "items", default: "[]", null: false
    t.text "options", default: "{}", null: false
    t.integer "total", default: 0, null: false
    t.integer "done", default: 0, null: false
    t.integer "count", default: 0, null: false
    t.string "message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "lease_token"
    t.datetime "leased_at"
    t.index ["member_id"], name: "index_bulk_tasks_on_member_id"
    t.index ["table_id"], name: "index_bulk_tasks_on_table_id"
  end

  create_table "changes", force: :cascade do |t|
    t.integer "page_id", null: false
    t.string "field_key", null: false
    t.text "old_value"
    t.text "new_value"
    t.integer "member_id"
    t.datetime "created_at", null: false
    t.integer "form_id"
    t.integer "rule_id"
    t.integer "import_id"
    t.index ["form_id"], name: "index_changes_on_form_id"
    t.index ["member_id"], name: "index_changes_on_member_id"
    t.index ["page_id", "created_at"], name: "index_changes_on_page_id_and_created_at"
    t.index ["page_id", "import_id"], name: "index_changes_on_page_id_and_import_id", where: "import_id IS NOT NULL"
    t.index ["rule_id"], name: "index_changes_on_rule_id"
    t.check_constraint "member_id IS NOT NULL OR form_id IS NOT NULL OR rule_id IS NOT NULL", name: "changes_have_an_actor"
  end

  create_table "comments", force: :cascade do |t|
    t.integer "page_id", null: false
    t.integer "member_id", null: false
    t.datetime "edited_at"
    t.datetime "deleted_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_comments_on_member_id"
    t.index ["page_id", "created_at"], name: "index_comments_on_page_id_and_created_at"
  end

  create_table "deliveries", force: :cascade do |t|
    t.integer "webhook_id"
    t.string "url", null: false
    t.text "secret_ciphertext"
    t.boolean "allow_private", default: false, null: false
    t.string "event", null: false
    t.text "payload", null: false
    t.string "state", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.string "claim_token"
    t.datetime "next_attempt_at"
    t.datetime "delivered_at"
    t.integer "last_status"
    t.string "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "signing_format", default: "datum", null: false
    t.index ["state", "next_attempt_at"], name: "index_deliveries_on_state_and_next_attempt_at"
    t.index ["webhook_id", "created_at"], name: "index_deliveries_on_webhook_id_and_created_at"
  end

  create_table "delivery_attempts", force: :cascade do |t|
    t.integer "delivery_id", null: false
    t.integer "webhook_id"
    t.integer "status"
    t.string "error"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.index ["delivery_id"], name: "index_delivery_attempts_on_delivery_id"
    t.index ["webhook_id", "created_at"], name: "index_delivery_attempts_on_webhook_id_and_created_at"
  end

  create_table "events", force: :cascade do |t|
    t.string "kind", null: false
    t.bigint "page_id", null: false
    t.bigint "table_id"
    t.bigint "member_id"
    t.text "payload", default: "{}", null: false
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_events_on_created_at"
    t.index ["kind"], name: "index_events_on_kind"
    t.index ["table_id"], name: "index_events_on_table_id"
  end

  create_table "fields", force: :cascade do |t|
    t.integer "table_id", null: false
    t.string "key"
    t.string "name", null: false
    t.string "type", null: false
    t.integer "position", default: 0, null: false
    t.boolean "primary", default: false, null: false
    t.text "options", default: "{}", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "table_id, lower(name)", name: "index_fields_on_table_id_and_lower_name", unique: true
    t.index ["table_id", "key"], name: "index_fields_on_table_id_and_key", unique: true
  end

  create_table "idempotency_keys", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "key", null: false
    t.string "fingerprint", null: false
    t.integer "status"
    t.text "resource_ids"
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_idempotency_keys_on_created_at"
    t.index ["member_id", "key"], name: "index_idempotency_keys_on_member_id_and_key", unique: true
  end

  create_table "imports", force: :cascade do |t|
    t.integer "member_id", null: false
    t.integer "parent_id"
    t.integer "table_id"
    t.integer "bulk_task_id"
    t.string "filename", null: false
    t.string "format", null: false
    t.string "state", default: "preview", null: false
    t.text "settings", default: "{}", null: false
    t.text "preview", default: "{}", null: false
    t.integer "total", default: 0, null: false
    t.integer "rows_done", default: 0, null: false
    t.integer "imported", default: 0, null: false
    t.text "report", default: "[]", null: false
    t.integer "refused_count", default: 0, null: false
    t.string "message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_imports_on_member_id"
    t.index ["table_id"], name: "index_imports_on_table_id"
  end

  create_table "invites", force: :cascade do |t|
    t.string "token_digest", null: false
    t.string "role", null: false
    t.integer "created_by_id", null: false
    t.integer "member_id"
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_invites_on_created_by_id"
    t.index ["member_id"], name: "index_invites_on_member_id"
    t.index ["token_digest"], name: "index_invites_on_token_digest", unique: true
  end

  create_table "links", force: :cascade do |t|
    t.integer "field_id", null: false
    t.integer "from_id", null: false
    t.integer "to_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["field_id", "from_id", "position"], name: "index_links_on_field_id_and_from_id_and_position"
    t.index ["field_id", "from_id", "to_id"], name: "index_links_on_field_id_and_from_id_and_to_id", unique: true
    t.index ["to_id"], name: "index_links_on_to_id"
  end

  create_table "members", force: :cascade do |t|
    t.string "name", null: false
    t.string "email"
    t.string "password_digest"
    t.string "kind", default: "person", null: false
    t.string "role", null: false
    t.datetime "deactivated_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "owner_id"
    t.datetime "removed_at"
    t.index ["email"], name: "index_members_on_email", unique: true
    t.index ["owner_id"], name: "index_members_on_owner_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "kind", null: false
    t.integer "page_id", null: false
    t.integer "actor_id"
    t.integer "comment_id"
    t.integer "change_id"
    t.string "message"
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.integer "times", default: 1, null: false
    t.integer "rule_id"
    t.integer "rule_run_id"
    t.index ["actor_id"], name: "index_notifications_on_actor_id"
    t.index ["change_id"], name: "index_notifications_on_change_id"
    t.index ["comment_id"], name: "index_notifications_on_comment_id"
    t.index ["created_at"], name: "index_notifications_on_created_at"
    t.index ["member_id", "created_at"], name: "index_notifications_on_member_id_and_created_at"
    t.index ["member_id", "page_id", "kind"], name: "index_notifications_unread_on_member_page_kind", where: "read_at IS NULL"
    t.index ["page_id"], name: "index_notifications_on_page_id"
    t.index ["rule_run_id"], name: "index_notifications_on_rule_run_id", unique: true
  end

  create_table "pages", force: :cascade do |t|
    t.integer "parent_id"
    t.string "kind", default: "page", null: false
    t.string "title", default: "", null: false
    t.integer "position", default: 0, null: false
    t.text "vals"
    t.integer "created_by_id"
    t.datetime "trashed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "body_version", default: 0, null: false
    t.boolean "restricted", default: false, null: false
    t.index ["created_by_id"], name: "index_pages_on_created_by_id"
    t.index ["id"], name: "index_pages_restricted", where: "restricted"
    t.index ["parent_id", "position"], name: "index_pages_on_parent_id_and_position"
    t.index ["trashed_at"], name: "index_pages_on_trashed_at"
    t.index ["updated_at"], name: "index_pages_on_updated_at"
  end

  create_table "password_resets", force: :cascade do |t|
    t.string "token_digest", null: false
    t.integer "member_id", null: false
    t.integer "created_by_id", null: false
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_password_resets_on_created_by_id"
    t.index ["member_id"], name: "index_password_resets_on_member_id"
    t.index ["token_digest"], name: "index_password_resets_on_token_digest", unique: true
  end

  create_table "rule_dates", force: :cascade do |t|
    t.integer "rule_id", null: false
    t.integer "row_id", null: false
    t.string "value", null: false
    t.datetime "created_at", null: false
    t.index ["row_id"], name: "index_rule_dates_on_row_id"
    t.index ["rule_id", "row_id", "value"], name: "index_rule_dates_on_rule_id_and_row_id_and_value", unique: true
  end

  create_table "rule_runs", force: :cascade do |t|
    t.integer "rule_id", null: false
    t.integer "row_id"
    t.integer "delivery_id"
    t.integer "depth", default: 1, null: false
    t.boolean "manual", default: false, null: false
    t.string "state", default: "queued", null: false
    t.string "message"
    t.string "claim_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["row_id"], name: "index_rule_runs_on_row_id"
    t.index ["rule_id", "id"], name: "index_rule_runs_on_rule_id_and_id"
    t.index ["rule_id", "state", "id"], name: "index_rule_runs_on_rule_id_and_state_and_id"
    t.index ["state", "updated_at"], name: "index_rule_runs_on_state_and_updated_at"
  end

  create_table "rules", force: :cascade do |t|
    t.integer "table_id", null: false
    t.integer "created_by_id", null: false
    t.string "name", null: false
    t.boolean "enabled", default: true, null: false
    t.string "disabled_reason"
    t.string "trigger", null: false
    t.text "trigger_settings", default: "{}", null: false
    t.string "action", null: false
    t.text "action_settings", default: "{}", null: false
    t.text "secret_ciphertext"
    t.integer "runs_per_hour", default: 10000, null: false
    t.datetime "watch_from"
    t.datetime "last_run_at"
    t.string "last_error"
    t.integer "runs_count", default: 0, null: false
    t.integer "failures_count", default: 0, null: false
    t.integer "failures_in_a_row", default: 0, null: false
    t.integer "skipped_count", default: 0, null: false
    t.datetime "window_started_at"
    t.integer "window_count", default: 0, null: false
    t.datetime "drain_queued_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_rules_on_created_by_id"
    t.index ["table_id"], name: "index_rules_on_table_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "last_active_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "secret_digest", null: false
    t.index ["member_id"], name: "index_sessions_on_member_id"
    t.index ["secret_digest"], name: "index_sessions_on_secret_digest", unique: true
  end

  create_table "shares", force: :cascade do |t|
    t.integer "page_id", null: false
    t.integer "member_id"
    t.string "level"
    t.string "token_digest"
    t.datetime "revoked_at"
    t.integer "created_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "view_id"
    t.text "switched_off_reason"
    t.text "view_guard"
    t.index ["created_by_id"], name: "index_shares_on_created_by_id"
    t.index ["member_id", "page_id"], name: "index_shares_on_member_id_and_page_id"
    t.index ["page_id", "member_id"], name: "index_shares_on_page_id_and_member_id", unique: true
    t.index ["page_id"], name: "index_shares_one_public_link", unique: true, where: "member_id IS NULL AND revoked_at IS NULL AND view_id IS NULL"
    t.index ["token_digest"], name: "index_shares_on_token_digest", unique: true
    t.index ["view_id"], name: "index_shares_on_view_id"
    t.index ["view_id"], name: "index_shares_one_view_link", unique: true, where: "member_id IS NULL AND revoked_at IS NULL AND view_id IS NOT NULL"
  end

  create_table "tokens", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "name", null: false
    t.string "token_digest", null: false
    t.datetime "last_used_at"
    t.string "last_used_ip"
    t.datetime "expires_at"
    t.datetime "revoked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["member_id"], name: "index_tokens_on_member_id"
    t.index ["token_digest"], name: "index_tokens_on_token_digest", unique: true
  end

  create_table "views", force: :cascade do |t|
    t.integer "table_id", null: false
    t.string "name", null: false
    t.string "layout", default: "grid", null: false
    t.integer "position", default: 0, null: false
    t.text "filters", default: "[]", null: false
    t.text "sorts", default: "[]", null: false
    t.text "group_by"
    t.text "hidden_fields", default: "[]", null: false
    t.text "field_order", default: "[]", null: false
    t.text "field_widths", default: "{}", null: false
    t.integer "frozen_fields", default: 1, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "card_fields", default: "[]", null: false
    t.text "hidden_columns", default: "[]", null: false
    t.text "collapsed_columns", default: "[]", null: false
    t.string "date_field"
    t.string "end_date_field"
    t.text "form_settings", default: "{}", null: false
    t.string "form_token_digest"
    t.text "summaries", default: "{}", null: false
    t.string "row_height", default: "compact", null: false
    t.index ["form_token_digest"], name: "index_views_on_form_token_digest", unique: true
    t.index ["table_id", "position"], name: "index_views_on_table_id_and_position"
  end

  create_table "webhooks", force: :cascade do |t|
    t.integer "created_by_id", null: false
    t.string "url", null: false
    t.text "secret_ciphertext", null: false
    t.text "table_ids"
    t.text "events", default: "[]", null: false
    t.boolean "allow_private", default: false, null: false
    t.datetime "failing_since"
    t.datetime "drain_queued_at"
    t.datetime "disabled_at"
    t.string "disabled_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "signing_format", default: "datum", null: false
    t.index ["created_by_id"], name: "index_webhooks_on_created_by_id"
  end

  create_table "workspace_exports", force: :cascade do |t|
    t.integer "member_id", null: false
    t.string "state", default: "queued", null: false
    t.string "token_digest", null: false
    t.datetime "expires_at", null: false
    t.datetime "used_at"
    t.datetime "revoked_at"
    t.string "message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "kind", default: "files", null: false
    t.index ["member_id"], name: "index_workspace_exports_on_member_id"
    t.index ["token_digest"], name: "index_workspace_exports_on_token_digest", unique: true
  end

  create_table "workspaces", force: :cascade do |t|
    t.integer "week_start", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "time_zone"
    t.date "today_on"
    t.text "demo", default: "{}", null: false
    t.string "instance_id", null: false
    t.string "feed_generation", null: false
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "bulk_tasks", "members"
  add_foreign_key "bulk_tasks", "pages", column: "table_id"
  add_foreign_key "changes", "members"
  add_foreign_key "changes", "pages"
  add_foreign_key "comments", "members"
  add_foreign_key "comments", "pages"
  add_foreign_key "deliveries", "webhooks", on_delete: :cascade
  add_foreign_key "delivery_attempts", "deliveries", on_delete: :cascade
  add_foreign_key "fields", "pages", column: "table_id"
  add_foreign_key "idempotency_keys", "members"
  add_foreign_key "imports", "members"
  add_foreign_key "invites", "members"
  add_foreign_key "invites", "members", column: "created_by_id"
  add_foreign_key "links", "fields", on_delete: :cascade
  add_foreign_key "links", "pages", column: "from_id", on_delete: :cascade
  add_foreign_key "links", "pages", column: "to_id", on_delete: :cascade
  add_foreign_key "members", "members", column: "owner_id"
  add_foreign_key "notifications", "changes", on_delete: :cascade
  add_foreign_key "notifications", "comments", on_delete: :cascade
  add_foreign_key "notifications", "members"
  add_foreign_key "notifications", "members", column: "actor_id"
  add_foreign_key "notifications", "pages", on_delete: :cascade
  add_foreign_key "pages", "members", column: "created_by_id"
  add_foreign_key "pages", "pages", column: "parent_id"
  add_foreign_key "password_resets", "members"
  add_foreign_key "password_resets", "members", column: "created_by_id"
  add_foreign_key "rule_dates", "pages", column: "row_id", on_delete: :cascade
  add_foreign_key "rule_dates", "rules", on_delete: :cascade
  add_foreign_key "rule_runs", "deliveries", on_delete: :nullify
  add_foreign_key "rule_runs", "pages", column: "row_id", on_delete: :cascade
  add_foreign_key "rule_runs", "rules", on_delete: :cascade
  add_foreign_key "rules", "members", column: "created_by_id"
  add_foreign_key "rules", "pages", column: "table_id", on_delete: :cascade
  add_foreign_key "sessions", "members"
  add_foreign_key "shares", "members"
  add_foreign_key "shares", "members", column: "created_by_id"
  add_foreign_key "shares", "pages"
  add_foreign_key "shares", "views", on_delete: :cascade
  add_foreign_key "tokens", "members"
  add_foreign_key "views", "pages", column: "table_id"
  add_foreign_key "webhooks", "members", column: "created_by_id"
  add_foreign_key "workspace_exports", "members"

  # Virtual tables defined in this database.
  # Note that virtual tables may not work with other database engines. Be careful if changing database.
  create_virtual_table "search_index", "fts5", ["title", "body", "content=''", "contentless_delete=1", "tokenize='unicode61 remove_diacritics 2'", "prefix='2 3'"]
end
