package com.example.teasy_pos

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import com.teasypay.sdk.core.SdkConfig
import com.teasypay.sdk.core.SdkDeviceManager
import com.teasypay.sdk.database.SdkDatabaseHandler
import com.teasypay.sdk.database.Transaction
import com.teasypay.sdk.dto.WithdrawalResponse
import com.teasypay.sdk.emv.ProfileManager
import com.teasypay.sdk.emv.TransactionManager
import com.teasypay.sdk.hardware.DeviceHal
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {

    private val channelName = "teasypay/sdk"
    private val progressChannelName = "teasypay/sdk_progress"
    private var progressChannel: MethodChannel? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        progressChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, progressChannelName)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "init" -> handleInit(call, result)
                "ensureUrovoStorage" -> handleUrovoStoragePrompt(result)
                "downloadProfile" -> handleProfileDownload(call, result)
                "startTransaction" -> handleTransaction(call, result)
                "getTransactions" -> handleGetTransactions(result)
                "getTerminalInfo" -> handleGetTerminalInfo(result)
                "setAutoPrintEnabled" -> handleSetAutoPrint(call, result)
                else -> result.notImplemented()
            }
        }
    }

    private fun handleInit(call: MethodCall, result: MethodChannel.Result) {
        val device = (call.argument<String>("device") ?: "topwise").lowercase()
        try {
            when (device) {
                "topwise" -> {
                    SdkDeviceManager.init(applicationContext)
                    runOnUiThread { result.success(true) }
                }
                else -> {
                    SdkDeviceManager.init(applicationContext, device) {
                        runOnUiThread { result.success(true) }
                    }
                }
            }
        } catch (e: Exception) {
            runOnUiThread { result.error("INIT_FAILED", e.message, null) }
        }
    }

    private fun handleUrovoStoragePrompt(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && !Environment.isExternalStorageManager()) {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName"),
                ),
            )
            result.success(false)
        } else {
            result.success(true)
        }
    }

    private fun handleProfileDownload(call: MethodCall, result: MethodChannel.Result) {
        val passcode = call.argument<String>("passcode") ?: ""
        ProfileManager.performFullProfileDownload(
            applicationContext,
            passcode,
            object : ProfileManager.ProfileDownloadCallback {
                override fun onProgress(message: String) {
                    runOnUiThread {
                        progressChannel?.invokeMethod("progress", message)
                    }
                }

                override fun onSuccess() {
                    runOnUiThread { result.success(true) }
                }

                override fun onFailure(error: String) {
                    runOnUiThread { result.error("PROFILE_FAILED", error, null) }
                }
            },
        )
    }

    private fun handleTransaction(call: MethodCall, result: MethodChannel.Result) {
        val amountNaira = call.argument<Double>("amount") ?: 0.0
        TransactionManager.startTransaction(
            this,
            amountNaira,
            object : TransactionManager.TransactionCallback {
                override fun onSuccess(response: WithdrawalResponse) {
                    runOnUiThread { result.success(responseToMap(response)) }
                }

                override fun onFailure(error: String) {
                    runOnUiThread { result.error("TXN_FAILED", error, null) }
                }
            },
        )
    }

    private fun handleGetTransactions(result: MethodChannel.Result) {
        ioExecutor.execute {
            try {
                val txns: List<Transaction> = SdkDatabaseHandler(applicationContext).allTransactions
                val maps = txns.map { transactionToMap(it) }
                runOnUiThread { result.success(maps) }
            } catch (e: Exception) {
                runOnUiThread { result.error("DB_ERROR", e.message, null) }
            }
        }
    }

    private fun handleGetTerminalInfo(result: MethodChannel.Result) {
        ioExecutor.execute {
            try {
                val cfg = SdkConfig(applicationContext)
                val serial = try {
                    DeviceHal.getDeviceManager()?.serialNumber ?: ""
                } catch (_: Exception) {
                    ""
                }
                val map = mapOf(
                    "tid" to cfg.terminalId,
                    "mid" to cfg.merchantId,
                    "merchantName" to cfg.merchantName,
                    "serial" to serial,
                )
                runOnUiThread { result.success(map) }
            } catch (e: Exception) {
                runOnUiThread { result.error("CONFIG_ERROR", e.message, null) }
            }
        }
    }

    private fun handleSetAutoPrint(call: MethodCall, result: MethodChannel.Result) {
        val enabled = call.argument<Boolean>("enabled") ?: true
        SdkConfig(applicationContext).isAutoPrintEnabled = enabled
        result.success(null)
    }

    private fun responseToMap(r: WithdrawalResponse): Map<String, Any?> = mapOf(
        "approved" to (r.responseCode == "00"),
        "responseCode" to r.responseCode,
        "responseMessage" to r.responseMessage,
        "rrn" to r.rrn,
        "authCode" to r.authCode,
        "transactionDate" to r.transactionDate,
        "stan" to r.stan,
        // v1.4.2 AAR: no masked PAN on WithdrawalResponse; chip flow may still log PAN in DB.
        "maskedPan" to null,
    )

    private fun transactionToMap(t: Transaction): Map<String, Any?> = mapOf(
        "rrn" to t.rrn,
        "amount" to t.amount,
        "responseCode" to t.responseCode,
        "authCode" to t.authCode,
        "date" to t.date,
        "maskedPan" to t.pan,
        "entryMode" to t.entryMode,
        "stan" to t.stan,
    )
}
