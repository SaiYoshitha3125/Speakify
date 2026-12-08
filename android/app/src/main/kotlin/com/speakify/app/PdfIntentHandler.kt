package com.speakify.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Extracts PDF URIs from Android ACTION_VIEW ("Open with") and ACTION_SEND ("Share") intents
 * and streams them into an app-private staging file while the temporary content:// read grant
 * is still valid.
 */
class PdfIntentHandler(private val context: Context) {

    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun extractUriFromIntent(intent: Intent?): Uri? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
            }
            else -> null
        }
    }

    /**
     * Copies the incoming URI to cacheDir/incoming_pdfs on a background thread so large PDFs
     * never cause an ANR on Android's main thread. Returns a map {path, displayName} via callback
     * on the main thread.
     */
    fun stagePdfUri(
        uri: Uri,
        onSuccess: (Map<String, String>) -> Unit,
        onError: (String) -> Unit
    ) {
        ioExecutor.execute {
            try {
                val displayName = resolveDisplayName(uri)
                val stagingDir = File(context.cacheDir, "incoming_pdfs").apply { mkdirs() }
                val safeFileName = "${UUID.randomUUID()}_${sanitizeFileName(displayName)}"
                val outFile = File(stagingDir, safeFileName)

                val inputStream = context.contentResolver.openInputStream(uri)
                    ?: throw IllegalStateException("Could not open input stream for URI: $uri")

                inputStream.use { input ->
                    FileOutputStream(outFile).use { output ->
                        val buffer = ByteArray(64 * 1024) // 64 KB streaming buffer for low RAM use
                        var totalBytes = 0L
                        while (true) {
                            val read = input.read(buffer)
                            if (read == -1) break
                            output.write(buffer, 0, read)
                            totalBytes += read
                        }
                        output.flush()
                        if (totalBytes == 0L) {
                            outFile.delete()
                            throw IllegalStateException("The shared PDF file is empty.")
                        }
                    }
                }

                val payload = mapOf(
                    "path" to outFile.absolutePath,
                    "displayName" to displayName
                )
                mainHandler.post { onSuccess(payload) }
            } catch (e: Exception) {
                val message = e.localizedMessage ?: "Failed to read incoming PDF file."
                mainHandler.post { onError(message) }
            }
        }
    }

    private fun resolveDisplayName(uri: Uri): String {
        if (uri.scheme == "content") {
            context.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = cursor.getString(idx)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        }
        val fallback = uri.lastPathSegment?.substringAfterLast('/') ?: "document.pdf"
        return if (fallback.lowercase().endsWith(".pdf")) fallback else "$fallback.pdf"
    }

    private fun sanitizeFileName(raw: String): String {
        val cleaned = raw.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        return if (cleaned.lowercase().endsWith(".pdf")) cleaned else "$cleaned.pdf"
    }
}
