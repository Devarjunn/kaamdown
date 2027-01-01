package com.example.kaamdown

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors

/**
 * Real Android SQLite local-first store inside noBackupFilesDir (never cloud-backed-up).
 * Strictly partitions every task, outbox op, and deletion tombstone by owner_key
 * ('guest' vs 'hosted:<origin>:<user_id>'). Zero new Gradle dependencies.
 */
class DeviceLocalDb(context: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "kaamdown/local_db")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val helper = DbHelper(context.applicationContext)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val owner = call.argument<String>("owner")?.trim().orEmpty()
        if (owner.isEmpty()) {
            result.error("bad_owner", "Owner key is required.", null)
            return
        }
        worker.execute {
            try {
                val reply: Any? = when (call.method) {
                    "loadAll" -> loadAll(owner)
                    "applyChanges" -> {
                        applyChanges(owner, call)
                        true
                    }
                    "upsertTask" -> {
                        val row = call.argument<Map<String, Any?>>("task")!!
                        upsertTask(owner, row)
                        true
                    }
                    "deleteTask" -> {
                        val taskId = call.argument<String>("taskId")!!
                        val deletedAt = (call.argument<Number>("deletedAtMs") ?: System.currentTimeMillis()).toLong()
                        deleteTask(owner, taskId, deletedAt)
                        true
                    }
                    "enqueueOp" -> {
                        val op = call.argument<Map<String, Any?>>("op")!!
                        enqueueOp(owner, op)
                        true
                    }
                    "removeOp" -> {
                        val opId = call.argument<String>("opId")!!
                        removeOp(owner, opId)
                        true
                    }
                    "clearOwner" -> {
                        clearOwner(owner)
                        true
                    }
                    "replaceOwnerTasks" -> {
                        val rawTasks = call.argument<List<Map<String, Any?>>>("tasks") ?: emptyList()
                        replaceOwnerTasks(owner, rawTasks)
                        true
                    }
                    "countTasks" -> countTasks(owner)
                    else -> {
                        main.post { result.notImplemented() }
                        return@execute
                    }
                }
                main.post { result.success(reply) }
            } catch (e: Exception) {
                main.post { result.error("db_error", "Local storage operation failed.", null) }
            }
        }
    }

    private fun countTasks(owner: String): Int {
        val db = helper.readableDatabase
        db.rawQuery("SELECT COUNT(*) FROM local_tasks WHERE owner_key = ?", arrayOf(owner)).use { c ->
            return if (c.moveToFirst()) c.getInt(0) else 0
        }
    }

    private fun loadAll(owner: String): String {
        val db = helper.readableDatabase
        val tasks = JSONArray()
        db.rawQuery(
            "SELECT id, title, notes, due_date, due_at_utc, done, created_at_utc, updated_at, sync_state, completed_at_utc " +
                "FROM local_tasks WHERE owner_key = ? ORDER BY created_at_utc ASC, id ASC",
            arrayOf(owner),
        ).use { c ->
            while (c.moveToNext()) {
                val obj = JSONObject()
                obj.put("id", c.getString(0))
                obj.put("title", c.getString(1))
                obj.put("notes", if (c.isNull(2)) JSONObject.NULL else c.getString(2))
                obj.put("due_date", if (c.isNull(3)) JSONObject.NULL else c.getString(3))
                obj.put("due_at_utc", if (c.isNull(4)) JSONObject.NULL else c.getString(4))
                obj.put("done", c.getInt(5) == 1)
                obj.put("created_at_utc", c.getString(6))
                obj.put("updated_at", c.getString(7))
                obj.put("sync_state", c.getString(8))
                obj.put("completed_at_utc", if (c.isNull(9)) JSONObject.NULL else c.getString(9))
                tasks.put(obj)
            }
        }

        val outbox = JSONArray()
        db.rawQuery(
            "SELECT op_id, task_id, op_kind, payload_json, expected_updated_at, attempts, created_at_ms " +
                "FROM outbox WHERE owner_key = ? ORDER BY created_at_ms ASC, rowid ASC",
            arrayOf(owner),
        ).use { c ->
            while (c.moveToNext()) {
                val obj = JSONObject()
                obj.put("op_id", c.getString(0))
                obj.put("task_id", c.getString(1))
                obj.put("op_kind", c.getString(2))
                obj.put("payload_json", c.getString(3))
                obj.put("expected_updated_at", if (c.isNull(4)) JSONObject.NULL else c.getString(4))
                obj.put("attempts", c.getInt(5))
                obj.put("created_at_ms", c.getLong(6))
                outbox.put(obj)
            }
        }

        val tombstones = JSONArray()
        db.rawQuery(
            "SELECT task_id FROM tombstones WHERE owner_key = ?",
            arrayOf(owner),
        ).use { c ->
            while (c.moveToNext()) {
                tombstones.put(c.getString(0))
            }
        }

        return JSONObject()
            .put("tasks", tasks)
            .put("outbox", outbox)
            .put("tombstones", tombstones)
            .toString()
    }

    private fun upsertTask(owner: String, row: Map<String, Any?>) {
        val db = helper.writableDatabase
        val cv = ContentValues().apply {
            put("owner_key", owner)
            put("id", row["id"] as String)
            put("title", row["title"] as String)
            val notes = row["notes"] as String?
            if (notes == null) putNull("notes") else put("notes", notes)
            val dueDate = row["due_date"] as String?
            if (dueDate == null) putNull("due_date") else put("due_date", dueDate)
            val dueAt = row["due_at_utc"] as String?
            if (dueAt == null) putNull("due_at_utc") else put("due_at_utc", dueAt)
            put("done", if (row["done"] == true) 1 else 0)
            val completedAt = row["completed_at_utc"] as String?
            if (completedAt == null) putNull("completed_at_utc") else put("completed_at_utc", completedAt)
            put("created_at_utc", row["created_at_utc"] as String)
            put("updated_at", row["updated_at"] as String)
            put("sync_state", (row["sync_state"] as String?) ?: "localOnly")
        }
        db.replaceOrThrow("local_tasks", null, cv)
    }

    private fun applyChanges(owner: String, call: MethodCall) {
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            for (id in call.argument<List<String>>("deleted").orEmpty()) {
                if (id.startsWith("local-")) {
                    db.delete("local_tasks", "owner_key = ? AND id = ?", arrayOf(owner, id))
                } else {
                    deleteTask(owner, id, System.currentTimeMillis())
                }
            }
            for (row in call.argument<List<Map<String, Any?>>>("tasks").orEmpty()) {
                upsertTask(owner, row)
            }
            for (id in call.argument<List<String>>("acknowledged").orEmpty()) {
                removeOp(owner, id)
            }
            for (op in call.argument<List<Map<String, Any?>>>("pending").orEmpty()) {
                enqueueOp(owner, op)
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun replaceOwnerTasks(owner: String, rows: List<Map<String, Any?>>) {
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            db.delete("local_tasks", "owner_key = ?", arrayOf(owner))
            for (row in rows) {
                upsertTask(owner, row)
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun deleteTask(owner: String, taskId: String, deletedAtMs: Long) {
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            db.delete("local_tasks", "owner_key = ? AND id = ?", arrayOf(owner, taskId))
            val tv = ContentValues().apply {
                put("owner_key", owner)
                put("task_id", taskId)
                put("deleted_at_ms", deletedAtMs)
            }
            db.replaceOrThrow("tombstones", null, tv)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    private fun enqueueOp(owner: String, op: Map<String, Any?>) {
        val db = helper.writableDatabase
        val cv = ContentValues().apply {
            put("owner_key", owner)
            put("op_id", op["op_id"] as String)
            put("task_id", op["task_id"] as String)
            put("op_kind", op["op_kind"] as String)
            put("payload_json", op["payload_json"] as String)
            val exp = op["expected_updated_at"] as String?
            if (exp == null) putNull("expected_updated_at") else put("expected_updated_at", exp)
            put("attempts", (op["attempts"] as? Number)?.toInt() ?: 0)
            put("created_at_ms", (op["created_at_ms"] as? Number)?.toLong() ?: System.currentTimeMillis())
        }
        db.replaceOrThrow("outbox", null, cv)
    }

    private fun removeOp(owner: String, opId: String) {
        helper.writableDatabase.delete("outbox", "owner_key = ? AND op_id = ?", arrayOf(owner, opId))
    }

    private fun clearOwner(owner: String) {
        val db = helper.writableDatabase
        db.beginTransaction()
        try {
            db.delete("local_tasks", "owner_key = ?", arrayOf(owner))
            db.delete("outbox", "owner_key = ?", arrayOf(owner))
            db.delete("tombstones", "owner_key = ?", arrayOf(owner))
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.shutdown()
        helper.close()
    }

    private class DbHelper(context: Context) : SQLiteOpenHelper(
        context,
        File(context.noBackupFilesDir, "kaamdown_local_v3.db").absolutePath,
        null,
        2,
    ) {
        override fun onConfigure(db: SQLiteDatabase) {
            super.onConfigure(db)
            db.enableWriteAheadLogging()
        }

        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL(
                """
                CREATE TABLE local_tasks (
                  owner_key TEXT NOT NULL,
                  id TEXT NOT NULL,
                  title TEXT NOT NULL,
                  notes TEXT,
                  due_date TEXT,
                  due_at_utc TEXT,
                  done INTEGER NOT NULL DEFAULT 0,
                  completed_at_utc TEXT,
                  created_at_utc TEXT NOT NULL,
                  updated_at TEXT NOT NULL,
                  sync_state TEXT NOT NULL DEFAULT 'localOnly',
                  PRIMARY KEY (owner_key, id)
                )
                """.trimIndent(),
            )
            db.execSQL(
                """
                CREATE TABLE outbox (
                  owner_key TEXT NOT NULL,
                  op_id TEXT NOT NULL,
                  task_id TEXT NOT NULL,
                  op_kind TEXT NOT NULL,
                  payload_json TEXT NOT NULL,
                  expected_updated_at TEXT,
                  attempts INTEGER NOT NULL DEFAULT 0,
                  created_at_ms INTEGER NOT NULL,
                  PRIMARY KEY (owner_key, op_id)
                )
                """.trimIndent(),
            )
            db.execSQL(
                """
                CREATE TABLE tombstones (
                  owner_key TEXT NOT NULL,
                  task_id TEXT NOT NULL,
                  deleted_at_ms INTEGER NOT NULL,
                  PRIMARY KEY (owner_key, task_id)
                )
                """.trimIndent(),
            )
            db.execSQL("CREATE INDEX idx_local_tasks_owner ON local_tasks(owner_key, created_at_utc)")
            db.execSQL("CREATE INDEX idx_outbox_owner ON outbox(owner_key, created_at_ms)")
        }

        override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
            // Additive migrations only: never clear or fabricate legacy completion times.
            if (oldVersion < 2) {
                db.execSQL("ALTER TABLE local_tasks ADD COLUMN completed_at_utc TEXT")
            }
        }
    }
}
