package com.thisstation.this_station

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.PackageInfo
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class AppUpdater(private val activity: Activity, private val channel: MethodChannel) {
    private val executor = Executors.newSingleThreadExecutor()
    private val busy = AtomicBoolean(false)
    private val folder get() = File(activity.cacheDir, "updates").apply { mkdirs() }
    private val prefs get() = activity.getSharedPreferences("app_updates", 0)
    private val pm get() = activity.packageManager
    private val flags get() = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
    private fun installed() = pm.getPackageInfo(activity.packageName, flags)

    fun handle(method: String, args: Map<*, *>, result: MethodChannel.Result) {
        try {
            when (method) {
                "info" -> result.success(mapOf("versionCode" to PackageInfoCompat.getLongVersionCode(installed()), "versionName" to installed().versionName))
                "download" -> download(args, result)
                "install" -> {
                    val file = checkedFile(args["path"] as String)
                    verifyApk(file)
                    if (Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) {
                        prefs.edit().putString("pending", file.absolutePath).apply()
                        activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")))
                        result.success("permission")
                    } else {
                        openInstaller(file)
                        result.success("installer")
                    }
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("UPDATE_ERROR", error.message ?: "업데이트를 진행하지 못했습니다.", null)
        }
    }

    fun resumePending() {
        val path = prefs.getString("pending", null) ?: return
        if (Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) return
        prefs.edit().remove("pending").apply()
        try { openInstaller(checkedFile(path)) } catch (_: Exception) { /* Recheck from the app on the next launch. */ }
    }

    private fun checkedFile(path: String): File {
        val file = File(path).canonicalFile
        require(file.parentFile == folder.canonicalFile && file.isFile && file.extension == "apk") { "설치 파일을 다시 다운로드해 주세요." }
        return file
    }

    @Suppress("DEPRECATION")
    private fun certificates(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else info.signatures
        return signatures.orEmpty().map { signature ->
            MessageDigest.getInstance("SHA-256").digest(signature.toByteArray()).joinToString("") { "%02x".format(it) }
        }.toSet()
    }

    private fun verifyApk(file: File): PackageInfo {
        val archive = pm.getPackageArchiveInfo(file.absolutePath, flags) ?: error("올바른 APK 파일이 아닙니다.")
        val current = installed()
        require(archive.packageName == activity.packageName) { "다른 앱의 설치 파일입니다." }
        require(PackageInfoCompat.getLongVersionCode(archive) > PackageInfoCompat.getLongVersionCode(current)) { "이미 같은 버전 또는 더 최신 버전이 설치되어 있습니다." }
        val certs = certificates(archive)
        require(certs.isNotEmpty() && certs == certificates(current)) { "기존 앱과 서명이 다른 설치 파일입니다." }
        return archive
    }

    private fun openInstaller(file: File) {
        verifyApk(file)
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
        activity.startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        })
    }

    private fun download(args: Map<*, *>, result: MethodChannel.Result) {
        require(busy.compareAndSet(false, true)) { "이미 다운로드 중입니다." }
        executor.execute {
            var partial: File? = null
            try {
                val address = args["url"] as String
                require(address.startsWith("https://github.com/tjdgns0618/thisstation-releases/releases/download/")) { "허용되지 않은 배포 주소입니다." }
                val hash = args["sha256"] as String
                require(hash.matches(Regex("[a-f0-9]{64}"))) { "다운로드 검증 정보가 없습니다." }
                val size = (args["size"] as Number).toLong()
                require(size in 1..314572800L) { "설치 파일 크기가 올바르지 않습니다." }
                val version = (args["versionCode"] as Number).toLong()
                require(version > PackageInfoCompat.getLongVersionCode(installed())) { "이미 최신 버전입니다." }
                folder.listFiles()?.forEach { it.delete() }
                val temp = File(folder, "$version.part")
                partial = temp
                var url = URL(address)
                var connection: HttpURLConnection? = null
                for (redirect in 0..5) {
                    require(url.protocol == "https" && (url.host == "github.com" || url.host.endsWith(".githubusercontent.com"))) { "허용되지 않은 다운로드 연결입니다." }
                    val next = (url.openConnection() as HttpURLConnection).apply {
                        instanceFollowRedirects = false
                        connectTimeout = 15000
                        readTimeout = 30000
                        setRequestProperty("User-Agent", "ThisStation-Android")
                        setRequestProperty("Accept-Encoding", "identity")
                    }
                    val status = next.responseCode
                    if (status in listOf(301, 302, 303, 307, 308)) {
                        val location = next.getHeaderField("Location")
                        next.disconnect()
                        require(location != null && redirect < 5) { "다운로드 연결이 너무 많이 변경되었습니다." }
                        url = URL(url, location)
                    } else {
                        require(status == 200) { "설치 파일을 받지 못했습니다. 잠시 후 다시 시도해 주세요." }
                        connection = next
                        break
                    }
                }
                val source = connection ?: error("다운로드 연결에 실패했습니다.")
                val digest = MessageDigest.getInstance("SHA-256")
                var received = 0L
                var reportedAt = 0L
                try {
                    source.inputStream.use { input -> temp.outputStream().use { output ->
                        val buffer = ByteArray(65536)
                        while (true) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            received += count
                            require(received <= size) { "설치 파일 크기가 일치하지 않습니다." }
                            digest.update(buffer, 0, count)
                            output.write(buffer, 0, count)
                            if (System.currentTimeMillis() - reportedAt > 500) {
                                val progress = received.toDouble() / size
                                activity.runOnUiThread { channel.invokeMethod("progress", progress) }
                                reportedAt = System.currentTimeMillis()
                            }
                        }
                    } }
                } finally { source.disconnect() }
                require(received == size && digest.digest().joinToString("") { "%02x".format(it) } == hash) { "파일 검증에 실패했습니다. 다시 다운로드해 주세요." }
                val apk = File(folder, "$version.apk")
                require(temp.renameTo(apk)) { "설치 파일을 저장하지 못했습니다." }
                partial = apk
                val archive = verifyApk(apk)
                require(PackageInfoCompat.getLongVersionCode(archive) == version) { "배포 버전과 APK 버전이 일치하지 않습니다." }
                partial = null
                activity.runOnUiThread { result.success(apk.absolutePath) }
            } catch (error: Exception) {
                partial?.delete()
                activity.runOnUiThread { result.error("UPDATE_DOWNLOAD", error.message ?: "다운로드에 실패했습니다.", null) }
            } finally { busy.set(false) }
        }
    }
}
