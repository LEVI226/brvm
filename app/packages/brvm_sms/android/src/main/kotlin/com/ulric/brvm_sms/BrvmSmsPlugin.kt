package com.ulric.brvm_sms

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.SmsManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Envoi de SMS natif (SmsManager) depuis le téléphone, y compris en tâche de fond.
 * La permission SEND_SMS est demandée côté Dart (permission_handler).
 */
class BrvmSmsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "brvm_sms")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canSend" -> result.success(
                context.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY) &&
                    context.checkSelfPermission(Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED
            )
            "send" -> {
                val to = call.argument<String>("to")
                val text = call.argument<String>("text")
                if (to.isNullOrBlank() || text.isNullOrBlank()) {
                    result.error("ARGS", "Numéro ou texte manquant", null)
                    return
                }
                if (context.checkSelfPermission(Manifest.permission.SEND_SMS) != PackageManager.PERMISSION_GRANTED) {
                    result.error("PERMISSION", "Permission SMS refusée", null)
                    return
                }
                try {
                    val sms: SmsManager = if (Build.VERSION.SDK_INT >= 31) {
                        context.getSystemService(SmsManager::class.java)
                    } else {
                        @Suppress("DEPRECATION") SmsManager.getDefault()
                    }
                    val parts = sms.divideMessage(text)
                    sms.sendMultipartTextMessage(to, null, parts, null, null)
                    result.success(parts.size)
                } catch (e: Exception) {
                    result.error("SEND", e.message ?: e.toString(), null)
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }
}
