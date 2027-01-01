package com.example.kaamdown

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Persists the hosted refresh token and optional cached owner metadata separately.
 *  Both files are AES-256-GCM encrypted in noBackupFilesDir with a fresh IV per write. */
class SessionVault(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "kaamdown/auth/session")
    private val main = Handler(Looper.getMainLooper())
    private val alias = "kaamdown.egjzqcrcmldgcfmzgkuv.session.v1"
    private val file = AtomicFile(File(context.noBackupFilesDir, alias))
    private val ownerFile = AtomicFile(File(context.noBackupFilesDir, "$alias.owner"))

    init {
        channel.setMethodCallHandler { call, reply ->
            // Order credential deletion with the last reminder update for this session.
            ReminderStore.worker.execute {
                try {
                    val result = when (call.method) {
                        "read" -> readFrom(file)
                        "save" -> {
                            // A crash or failed metadata write must not pair a new
                            // credential with the previous owner's offline tasks.
                            ownerFile.delete()
                            check(!ownerFile.baseFile.exists())
                            saveTo(file, call.arguments as String)
                            null
                        }
                        "readOwner" -> readFrom(ownerFile)
                        "saveOwner" -> {
                            saveTo(ownerFile, call.arguments as String)
                            null
                        }
                        "clear" -> {
                            file.delete()
                            ownerFile.delete()
                            check(!file.baseFile.exists())
                            check(!ownerFile.baseFile.exists())
                            ReminderStore(context).pauseHosted()
                            KeyStore.getInstance("AndroidKeyStore").apply {
                                load(null)
                                if (containsAlias(alias)) deleteEntry(alias)
                            }
                            null
                        }
                        else -> {
                            main.post { reply.notImplemented() }
                            return@execute
                        }
                    }
                    main.post { reply.success(result) }
                } catch (_: Exception) {
                    main.post { reply.error("session_storage", "Session storage unavailable.", null) }
                }
            }
        }
    }

    private fun key(create: Boolean): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = store.getKey(alias, null) as? SecretKey
        if (existing != null) return existing
        check(create)
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return generator.generateKey()
    }

    private fun readFrom(target: AtomicFile): String? {
        val data = try {
            target.readFully()
        } catch (_: FileNotFoundException) {
            return null
        }
        require(data.size > 12 + 16)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, data, 0, 12))
        return String(cipher.doFinal(data, 12, data.size - 12), Charsets.UTF_8)
    }

    private fun saveTo(target: AtomicFile, value: String) {
        require(value.isNotBlank())
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        check(cipher.iv.size == 12)
        val encrypted = cipher.iv + cipher.doFinal(value.toByteArray())
        val output = target.startWrite()
        try {
            output.write(encrypted)
            target.finishWrite(output)
        } catch (failure: Exception) {
            target.failWrite(output)
            throw failure
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
