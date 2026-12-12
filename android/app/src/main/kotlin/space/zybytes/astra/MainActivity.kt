package space.zybytes.astra

import android.app.*
import android.content.*
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.security.keystore.*
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.*
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

private const val channel = "astra.reminders"
private const val alias = "astra.db"
private fun Context.prefs() = getSharedPreferences("vault",Context.MODE_PRIVATE)
private fun Context.alarms() = getSystemService(AlarmManager::class.java)
private fun Context.notes() = getSystemService(NotificationManager::class.java)
private fun Context.precise() = Build.VERSION.SDK_INT < 31 || alarms().canScheduleExactAlarms()
private fun Context.enabled() = notes().areNotificationsEnabled() &&
    (Build.VERSION.SDK_INT < 26 || notes().getNotificationChannel(channel)?.importance != 0)
private fun Context.secret(value:String, encrypt:Boolean):String {
    val store=KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    val key=store.getKey(alias,null) ?: KeyGenerator.getInstance("AES","AndroidKeyStore").run {
        init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes("GCM").setEncryptionPaddings("NoPadding").setKeySize(256).build())
        generateKey()
    }
    val cipher=Cipher.getInstance("AES/GCM/NoPadding")
    if(encrypt){
        cipher.init(Cipher.ENCRYPT_MODE,key)
        return Base64.encodeToString(cipher.iv+cipher.doFinal(value.toByteArray()),Base64.NO_WRAP)
    }
    val bytes=Base64.decode(value,Base64.NO_WRAP)
    cipher.init(Cipher.DECRYPT_MODE,key,GCMParameterSpec(128,bytes,0,12))
    return String(cipher.doFinal(bytes,12,bytes.size-12))
}
private fun Context.plan()=JSONObject(prefs().getString("plan","{}")!!)
private fun Context.ticket(id:Int)=PendingIntent.getBroadcast(this,id,
    Intent(this,Bell::class.java).setAction("ring").putExtra("id",id),
    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
private fun Context.applyPlan(next:JSONObject,force:Boolean=false){
    val old=plan()
    for(k in old.keys()) if(!next.has(k)){
        alarms().cancel(ticket(k.toInt()))
        if(old.getJSONObject(k).getLong("time")>System.currentTimeMillis()) notes().cancel(k.toInt())
    }
    prefs().edit().putString("plan",next.toString()).apply()
    for(k in next.keys()){
        val at=next.getJSONObject(k).getLong("time")
        if(at<=System.currentTimeMillis() || (!force && old.optJSONObject(k)?.optLong("time")==at)) continue
        val pi=ticket(k.toInt())
        if(precise()) alarms().setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pi)
        else alarms().setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pi)
    }
}
class Bell:BroadcastReceiver(){
    override fun onReceive(c:Context,i:Intent){
        if(i.action!="ring"){ c.applyPlan(c.plan(),true); return }
        val id=i.getIntExtra("id",0)
        val item=c.plan().optJSONObject(id.toString()) ?: return
        if(!c.enabled()) return
        val task=item.getString("task")
        fun launch(action:String)=PendingIntent.getActivity(c,id,
            Intent(c,MainActivity::class.java).setAction(action).putExtra("task",task)
                .putExtra("id",id).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder=if(Build.VERSION.SDK_INT>=26) Notification.Builder(c,channel) else Notification.Builder(c)
        val title=runCatching { c.secret(item.getString("label"),false) }.getOrDefault("待办提醒")
        val n=builder.setSmallIcon(R.drawable.bell).setContentTitle(title)
            .setContentText("到提醒时间了").setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(Notification.CATEGORY_REMINDER).setPriority(Notification.PRIORITY_MAX)
            .setDefaults(Notification.DEFAULT_ALL).setAutoCancel(false).setContentIntent(launch("view"))
            .addAction(0,"完成",launch("done")).addAction(0,"推迟 30 分钟",launch("later")).build()
        c.prefs().edit().putString("active$id",task).apply()
        c.notes().notify(id,n)
    }
}
class MainActivity:FlutterActivity(){
    private var pending:MethodChannel.Result?=null
    private lateinit var bridge:MethodChannel
    private fun status()=mapOf("notify" to enabled(),"exact" to precise())
    private fun finishRequest(){ pending?.success(status()); pending=null }
    private fun exact(){
        if(enabled() && !precise() && Build.VERSION.SDK_INT>=31){
            try { startActivityForResult(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                Uri.parse("package:$packageName")),82); return } catch(_:ActivityNotFoundException){}
        }
        finishRequest()
    }
    override fun onRequestPermissionsResult(code:Int, permissions:Array<out String>, grants:IntArray){
        super.onRequestPermissionsResult(code,permissions,grants)
        if(code==81) exact()
    }
    override fun onActivityResult(code:Int,result:Int,data:Intent?){
        super.onActivityResult(code,result,data)
        if(code==82) finishRequest()
    }
    override fun onNewIntent(i:Intent){
        super.onNewIntent(i)
        setIntent(i)
        bridge.invokeMethod("wake",null)
    }
    override fun configureFlutterEngine(engine:FlutterEngine){
        super.configureFlutterEngine(engine)
        if(Build.VERSION.SDK_INT>=26) notes().createNotificationChannel(
            NotificationChannel(channel,"待办提醒",NotificationManager.IMPORTANCE_HIGH).apply { enableVibration(true) })
        bridge=MethodChannel(engine.dartExecutor.binaryMessenger,"astra/os")
        bridge.setMethodCallHandler { call,r ->
          try {
            when(call.method){
                "read" -> r.success(prefs().getString("db",null)?.let {secret(it,false)})
                "write" -> {check(prefs().edit().putString("db",secret(call.arguments as String,true)).commit());r.success(null)}
                "status" -> r.success(status())
                "request" -> {
                    pending=r
                    if(Build.VERSION.SDK_INT>=33 && checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=0)
                        requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"),81)
                    else exact()
                }
                "settings" -> {
                    val page=if(Build.VERSION.SDK_INT>=26) Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE,packageName) else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:$packageName"))
                    startActivity(page);r.success(null)
                }
                "plan" -> {
                    val obj=JSONObject(call.arguments as String)
                    for(k in obj.keys()){
                        val row=obj.getJSONObject(k)
                        row.put("label",secret(row.getString("label"),true))
                    }
                    applyPlan(obj, prefs().getBoolean("exact",false)!=precise())
                    prefs().edit().putBoolean("exact",precise()).apply()
                    r.success(null)
                }
                "cancel" -> {
                    for((k,v) in prefs().all) if(k.startsWith("active") && v==call.arguments){
                        notes().cancel(k.substring(6).toInt());prefs().edit().remove(k).apply()
                    }
                    r.success(null)
                }
                "action" -> {
                    val task=intent.getStringExtra("task")
                    r.success(if(task==null) null else mapOf("id" to task,"op" to intent.action))
                    intent.removeExtra("task")
                }
                "clear" -> {
                    applyPlan(JSONObject()); notes().cancelAll()
                    check(prefs().edit().clear().commit())
                    KeyStore.getInstance("AndroidKeyStore").apply { load(null);deleteEntry(alias) }
                    r.success(null)
                }
                else -> r.notImplemented()
            }
          } catch(e:Exception){pending=null;r.error("os",e.javaClass.simpleName,null)}
        }
    }
}
