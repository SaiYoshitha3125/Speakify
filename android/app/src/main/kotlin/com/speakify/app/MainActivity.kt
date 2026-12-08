package com.speakify.app

import android.content.Intent
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Extends AudioServiceActivity (instead of FlutterActivity) so the FlutterEngine
 * is shared with audio_service's background MediaBrowserService.
 */
class MainActivity : AudioServiceActivity() {

    companion object {
        private const val METHOD_CHANNEL = "com.speakify.app/pdf_intent"
        private const val EVENT_CHANNEL = "com.speakify.app/pdf_intent_events"
    }

    private val pdfIntentHandler: PdfIntentHandler by lazy {
        PdfIntentHandler(applicationContext)
    }
    private val systemActionsHandler: SystemActionsHandler by lazy {
        SystemActionsHandler(this)
    }
    private var eventSink: EventChannel.EventSink? = null

    // Holds a PDF staged during cold start until Flutter queries getInitialPdfIntent.
    private var pendingInitialPdf: Map<String, String>? = null
    private var pendingInitialError: String? = null
    private var pendingInitialResult: MethodChannel.Result? = null
    private var isStagingInitial = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingIntent(intent, isColdStart = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent, isColdStart = false)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialPdfIntent" -> {
                        when {
                            pendingInitialPdf != null -> {
                                result.success(pendingInitialPdf)
                                pendingInitialPdf = null
                            }
                            pendingInitialError != null -> {
                                result.error("PDF_INTENT_ERROR", pendingInitialError, null)
                                pendingInitialError = null
                            }
                            isStagingInitial -> {
                                // Still copying a large PDF on background thread; reply once done.
                                pendingInitialResult = result
                            }
                            else -> result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SystemActionsHandler.CHANNEL_NAME
        ).setMethodCallHandler(systemActionsHandler)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (systemActionsHandler.handlePermissionsResult(requestCode, grantResults)) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun handleIncomingIntent(intent: Intent?, isColdStart: Boolean) {
        val uri = pdfIntentHandler.extractUriFromIntent(intent) ?: return

        if (isColdStart) {
            isStagingInitial = true
        }

        pdfIntentHandler.stagePdfUri(
            uri = uri,
            onSuccess = { payload ->
                if (isColdStart) {
                    isStagingInitial = false
                    val deferred = pendingInitialResult
                    if (deferred != null) {
                        deferred.success(payload)
                        pendingInitialResult = null
                    } else {
                        pendingInitialPdf = payload
                    }
                } else {
                    eventSink?.success(payload)
                }
            },
            onError = { message ->
                if (isColdStart) {
                    isStagingInitial = false
                    val deferred = pendingInitialResult
                    if (deferred != null) {
                        deferred.error("PDF_INTENT_ERROR", message, null)
                        pendingInitialResult = null
                    } else {
                        pendingInitialError = message
                    }
                } else {
                    eventSink?.error("PDF_INTENT_ERROR", message, null)
                }
            }
        )
    }
}
