package dev.rotech.rotech

import android.app.Activity
import android.content.*
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.*
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.KeyGenerator
import javax.crypto.Mac

class Personal(private val host: Activity) {
    private val prefs=host.getSharedPreferences("lock",Context.MODE_PRIVATE)
    private val file=File(host.filesDir,"portrait.png")
    private var picker:MethodChannel.Result?=null
    private val keyName="rotech.settings"
    val locked get()=prefs.contains("pin")
    val photo get()=if(file.exists()) file.readBytes() else null

    private fun digest(pin:String):ByteArray {
        require(pin.matches(Regex("[0-9]{4,8}")))
        val store=KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val key=store.getKey(keyName,null) ?: KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_HMAC_SHA256,"AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(keyName,KeyProperties.PURPOSE_SIGN)
                .setDigests(KeyProperties.DIGEST_SHA256).build())
            generateKey()
        }
        return Mac.getInstance("HmacSHA256").run { init(key); doFinal(pin.toByteArray()) }
    }
    fun pin(old:String?, next:String?):String {
        val now=System.currentTimeMillis()
        if(prefs.getLong("retry",0)>now) return "Try again in 30 seconds"
        if(locked && (old==null || !MessageDigest.isEqual(digest(old),
            Base64.decode(prefs.getString("pin",""),Base64.NO_WRAP)))) {
            val fails=prefs.getInt("fails",0)+1
            prefs.edit().putInt("fails",fails%5).putLong("retry",if(fails>=5) now+30000 else 0).apply()
            return if(fails>=5) "Try again in 30 seconds" else "Incorrect PIN"
        }
        require(locked || next!=null)
        val edit=prefs.edit().remove("retry").remove("fails")
        if(next!=null) edit.putString("pin",Base64.encodeToString(digest(next),Base64.NO_WRAP))
        check(edit.commit())
        return ""
    }
    fun pick(result:MethodChannel.Result) {
        check(picker==null)
        host.startActivityForResult(Intent(Intent.ACTION_GET_CONTENT).apply {
            type="image/*"; addCategory(Intent.CATEGORY_OPENABLE)
        },72)
        picker=result
    }
    fun picked(uri:Uri?) {
        val r=picker ?: return
        picker=null
        if(uri==null) { r.success(null); return }
        Thread {
            try {
                require(uri.scheme=="content")
                val opts=BitmapFactory.Options().apply { inJustDecodeBounds=true; inSampleSize=1 }
                host.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it,null,opts) }
                require(opts.outWidth>0 && opts.outHeight>0)
                while(maxOf(opts.outWidth,opts.outHeight)/opts.inSampleSize>1024) opts.inSampleSize*=2
                opts.inJustDecodeBounds=false
                val src=host.contentResolver.openInputStream(uri)?.use {
                    BitmapFactory.decodeStream(it,null,opts)
                } ?: error("Invalid image")
                val side=minOf(src.width,src.height)
                val square=Bitmap.createBitmap(src,(src.width-side)/2,(src.height-side)/2,side,side)
                file.outputStream().use {
                    check(Bitmap.createScaledBitmap(square,256,256,true).compress(Bitmap.CompressFormat.PNG,100,it))
                }
                r.success(photo)
            } catch(e:Exception) { r.error("photo","Choose a different image",null) }
        }.start()
    }
    fun clear() { file.delete() }
    fun shortcut():Boolean {
        if(Build.VERSION.SDK_INT<26) return false
        val manager=host.getSystemService(ShortcutManager::class.java) ?: return false
        if(!manager.isRequestPinShortcutSupported) return false
        val bitmap=BitmapFactory.decodeFile(file.path) ?: return false
        val item=ShortcutInfo.Builder(host,"rotech-photo").setShortLabel("Rotech")
            .setIcon(Icon.createWithBitmap(bitmap))
            .setIntent(Intent(host,MainActivity::class.java).setAction(Intent.ACTION_VIEW)).build()
        if(manager.pinnedShortcuts.any{it.id==item.id}) return manager.updateShortcuts(listOf(item))
        return manager.requestPinShortcut(item,null)
    }
}