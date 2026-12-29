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

ActiveRecord::Schema[8.1].define(version: 2026_12_29_130000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "actions", force: :cascade do |t|
    t.bigint "actionable_id"
    t.string "actionable_type"
    t.string "content"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["actionable_type", "actionable_id"], name: "index_actions_on_actionable"
    t.index ["created_at"], name: "index_actions_on_created_at"
    t.index ["user_id"], name: "index_actions_on_user_id"
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "boxes", force: :cascade do |t|
    t.bigint "category_id", null: false
    t.datetime "created_at", null: false
    t.boolean "electronic"
    t.integer "nb_toys"
    t.string "status", default: "pending", null: false
    t.string "tri_checks", default: [], null: false, array: true
    t.datetime "updated_at", null: false
    t.index ["category_id"], name: "index_boxes_on_category_id"
    t.index ["created_at"], name: "index_boxes_on_created_at"
    t.index ["status"], name: "index_boxes_on_status"
  end

  create_table "categories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.decimal "gamme_minutes", precision: 5, scale: 1
    t.string "icon", default: "fa-tag"
    t.boolean "mixed", default: false, null: false
    t.string "name"
    t.boolean "retired", default: false, null: false
    t.datetime "updated_at", null: false
  end

  create_table "projet_leviers", force: :cascade do |t|
    t.boolean "actif", default: true, null: false
    t.datetime "created_at", null: false
    t.string "module_code", null: false
    t.integer "numero", null: false
    t.integer "progression", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["module_code", "numero"], name: "index_projet_leviers_on_module_code_and_numero", unique: true
  end

  create_table "quality_checks", force: :cascade do |t|
    t.string "causes", default: [], null: false, array: true
    t.bigint "checker_id"
    t.text "cq_comment"
    t.datetime "created_at", null: false
    t.string "decision", null: false
    t.integer "nc_slot"
    t.text "operator_comment"
    t.bigint "operator_id"
    t.datetime "resolved_at"
    t.datetime "reworked_at"
    t.integer "round", null: false
    t.string "stage", default: "cq", null: false
    t.bigint "toy_id", null: false
    t.datetime "updated_at", null: false
    t.index ["checker_id"], name: "index_quality_checks_on_checker_id"
    t.index ["created_at"], name: "index_quality_checks_on_created_at"
    t.index ["decision", "reworked_at"], name: "index_quality_checks_on_decision_and_reworked_at"
    t.index ["operator_id"], name: "index_quality_checks_on_operator_id"
    t.index ["toy_id"], name: "index_quality_checks_on_toy_id"
  end

  create_table "quality_settings", force: :cascade do |t|
    t.integer "am_cutoff", default: 780, null: false
    t.integer "am_end", default: 765, null: false
    t.integer "am_start", default: 510, null: false
    t.integer "break_minutes", default: 15, null: false
    t.datetime "created_at", null: false
    t.decimal "discard_minutes", precision: 5, scale: 1, default: "5.0", null: false
    t.integer "min_sample", default: 20, null: false
    t.integer "nc_slots", default: 14, null: false
    t.integer "pm_cutoff", default: 1020, null: false
    t.integer "pm_end", default: 1005, null: false
    t.integer "pm_start", default: 810, null: false
    t.integer "red_after_days", default: 3, null: false
    t.integer "rework_percent", default: 50, null: false
    t.integer "target_saturation", default: 80, null: false
    t.integer "target_tri", default: 95, null: false
    t.integer "target_valo", default: 90, null: false
    t.datetime "updated_at", null: false
  end

  create_table "skills", force: :cascade do |t|
    t.bigint "category_id", null: false
    t.datetime "created_at", null: false
    t.bigint "granted_by_id"
    t.string "post", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["category_id"], name: "index_skills_on_category_id"
    t.index ["granted_by_id"], name: "index_skills_on_granted_by_id"
    t.index ["user_id", "category_id", "post"], name: "index_skills_on_user_id_and_category_id_and_post", unique: true
    t.index ["user_id"], name: "index_skills_on_user_id"
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.bigint "channel_hash", null: false
    t.datetime "created_at", null: false
    t.binary "payload", null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_cache_entries", force: :cascade do |t|
    t.integer "byte_size", null: false
    t.datetime "created_at", null: false
    t.binary "key", null: false
    t.bigint "key_hash", null: false
    t.binary "value", null: false
    t.index ["byte_size"], name: "index_solid_cache_entries_on_byte_size"
    t.index ["key_hash", "byte_size"], name: "index_solid_cache_entries_on_key_hash_and_byte_size"
    t.index ["key_hash"], name: "index_solid_cache_entries_on_key_hash", unique: true
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "toys", force: :cascade do |t|
    t.string "admin_comment", limit: 255
    t.bigint "assignee_id"
    t.string "barcode"
    t.bigint "box_id", null: false
    t.bigint "category_id"
    t.boolean "ce_mark", default: false
    t.boolean "clean"
    t.boolean "complete"
    t.datetime "created_at", null: false
    t.string "discard_causes", default: [], null: false, array: true
    t.boolean "french", default: false
    t.string "location", default: "En attente de validation"
    t.bigint "operator_id"
    t.text "operator_note"
    t.boolean "playable"
    t.decimal "price"
    t.datetime "priced_at"
    t.bigint "priced_by_id"
    t.decimal "real_price"
    t.boolean "safe", default: false
    t.boolean "sold", default: false, null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["assignee_id"], name: "index_toys_on_assignee_id"
    t.index ["box_id"], name: "index_toys_on_box_id"
    t.index ["category_id"], name: "index_toys_on_category_id"
    t.index ["created_at"], name: "index_toys_on_created_at"
    t.index ["operator_id"], name: "index_toys_on_operator_id"
    t.index ["price"], name: "index_toys_on_price"
    t.index ["priced_by_id"], name: "index_toys_on_priced_by_id"
    t.index ["sold"], name: "index_toys_on_sold"
    t.index ["status"], name: "index_toys_on_status"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.boolean "disabled", default: false, null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.datetime "locked_at"
    t.datetime "qr_created_at"
    t.string "qr_token_digest"
    t.boolean "quality_manager", default: false, null: false
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "unlock_token"
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["qr_token_digest"], name: "index_users_on_qr_token_digest", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["unlock_token"], name: "index_users_on_unlock_token", unique: true
  end

  create_table "work_sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "ended_at"
    t.string "post", null: false
    t.datetime "started_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "started_at"], name: "index_work_sessions_on_user_id_and_started_at"
  end

  add_foreign_key "actions", "users"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "boxes", "categories"
  add_foreign_key "quality_checks", "toys"
  add_foreign_key "quality_checks", "users", column: "checker_id", on_delete: :nullify
  add_foreign_key "quality_checks", "users", column: "operator_id", on_delete: :nullify
  add_foreign_key "skills", "categories", on_delete: :cascade
  add_foreign_key "skills", "users", column: "granted_by_id", on_delete: :nullify
  add_foreign_key "skills", "users", on_delete: :cascade
  add_foreign_key "toys", "boxes"
  add_foreign_key "toys", "categories"
  add_foreign_key "toys", "users", column: "assignee_id", on_delete: :nullify
  add_foreign_key "toys", "users", column: "operator_id", on_delete: :nullify
  add_foreign_key "toys", "users", column: "priced_by_id", on_delete: :nullify
  add_foreign_key "work_sessions", "users", on_delete: :cascade
end
