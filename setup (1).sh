#!/bin/bash
set -e
# Generates the Android project files. Run from repo root (index.html must be here).
cat > settings.gradle <<'RUDRA_EOF'
pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories { google(); mavenCentral() }
}
rootProject.name = "RudraDiet"
include ':app'
RUDRA_EOF
cat > build.gradle <<'RUDRA_EOF'
plugins {
    id 'com.android.application' version '8.5.2' apply false
}
RUDRA_EOF
cat > gradle.properties <<'RUDRA_EOF'
org.gradle.jvmargs=-Xmx2g -Dfile.encoding=UTF-8
android.nonTransitiveRClass=true
RUDRA_EOF
mkdir -p app
cat > app/build.gradle <<'RUDRA_EOF'
plugins {
    id 'com.android.application'
}
android {
    namespace 'com.rudra.dietworkout'
    compileSdk 34
    defaultConfig {
        applicationId 'com.rudra.dietworkout'
        minSdk 24
        targetSdk 34
        versionCode 1
        versionName '1.0'
    }
    signingConfigs {
        debug {
            storeFile file('debug.p12')
            storePassword 'rudra123'
            keyAlias 'rudra'
            keyPassword 'rudra123'
            storeType 'pkcs12'
        }
    }
    compileOptions {
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17
    }
}
RUDRA_EOF
mkdir -p app/src/main
cat > app/src/main/AndroidManifest.xml <<'RUDRA_EOF'
<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACTIVITY_RECOGNITION"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_HEALTH"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-feature android:name="android.hardware.sensor.stepcounter" android:required="false"/>
    <application
        android:label="@string/app_name"
        android:icon="@drawable/ic_launcher"
        android:allowBackup="true"
        android:theme="@android:style/Theme.DeviceDefault.NoActionBar">
        <activity
            android:name=".MainActivity"
            android:exported="true"
            android:configChanges="orientation|screenSize|keyboardHidden|uiMode">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
        <service
            android:name=".StepService"
            android:exported="false"
            android:foregroundServiceType="health"/>
    </application>
</manifest>
RUDRA_EOF
mkdir -p app/src/main/java/com/rudra/dietworkout
cat > app/src/main/java/com/rudra/dietworkout/MainActivity.java <<'RUDRA_EOF'
package com.rudra.dietworkout;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import java.util.ArrayList;

public class MainActivity extends Activity {
    WebView wv;

    SharedPreferences prefs() {
        return getSharedPreferences("steps", 0);
    }

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setStatusBarColor(Color.parseColor("#06170f"));
        getWindow().setNavigationBarColor(Color.parseColor("#06170f"));
        wv = new WebView(this);
        wv.setBackgroundColor(Color.parseColor("#06170f"));
        setContentView(wv);
        WebSettings s = wv.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        wv.setWebChromeClient(new WebChromeClient());
        wv.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                String u = r.getUrl().toString();
                if (u.startsWith("file:")) return false;
                startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(u)));
                return true;
            }
        });
        wv.addJavascriptInterface(new Bridge(), "RudraSteps");
        wv.loadUrl("file:///android_asset/index.html");
        askPerms();
    }

    @Override
    protected void onResume() {
        super.onResume();
        startSvc();
    }

    boolean hasAR() {
        return Build.VERSION.SDK_INT < 29
                || checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED;
    }

    void askPerms() {
        if (Build.VERSION.SDK_INT < 23) {
            startSvc();
            return;
        }
        ArrayList<String> need = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 29 && !hasAR()) need.add(Manifest.permission.ACTIVITY_RECOGNITION);
        if (Build.VERSION.SDK_INT >= 33
                && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            need.add(Manifest.permission.POST_NOTIFICATIONS);
        if (need.isEmpty()) startSvc();
        else requestPermissions(need.toArray(new String[0]), 1);
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] perms, int[] res) {
        super.onRequestPermissionsResult(code, perms, res);
        startSvc();
    }

    void startSvc() {
        if (!hasAR()) return;
        if (!prefs().getBoolean("on", true)) return;
        Intent i = new Intent(this, StepService.class);
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i);
        else startService(i);
    }

    class Bridge {
        @JavascriptInterface
        public int getSteps(String day) {
            return prefs().getInt("h_" + day, 0);
        }

        @JavascriptInterface
        public boolean isRunning() {
            return StepService.running;
        }

        @JavascriptInterface
        public void start() {
            prefs().edit().putBoolean("on", true).apply();
            runOnUiThread(() -> {
                if (hasAR()) startSvc();
                else askPerms();
            });
        }

        @JavascriptInterface
        public void stop() {
            prefs().edit().putBoolean("on", false).apply();
            stopService(new Intent(MainActivity.this, StepService.class));
        }

        @JavascriptInterface
        public void setGoal(int g) {
            prefs().edit().putInt("goal", g).apply();
        }
    }
}
RUDRA_EOF
mkdir -p app/src/main/java/com/rudra/dietworkout
cat > app/src/main/java/com/rudra/dietworkout/StepService.java <<'RUDRA_EOF'
package com.rudra.dietworkout;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ServiceInfo;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.os.Build;
import android.os.IBinder;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

public class StepService extends Service implements SensorEventListener {
    static volatile boolean running = false;
    static final String CH = "steps";
    static final int ID = 7;
    SensorManager sm;
    SharedPreferences p;
    long lastNotify = 0;
    int shown = -1;

    @Override
    public IBinder onBind(Intent i) {
        return null;
    }

    @Override
    public void onCreate() {
        super.onCreate();
        p = getSharedPreferences("steps", 0);
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
            NotificationChannel c = new NotificationChannel(CH, "Step counter", NotificationManager.IMPORTANCE_LOW);
            c.setShowBadge(false);
            nm.createNotificationChannel(c);
        }
    }

    static String today() {
        return new SimpleDateFormat("yyyy-MM-dd", Locale.US).format(new Date());
    }

    @Override
    public int onStartCommand(Intent i, int f, int id) {
        String d = today();
        Notification n = build(p.getInt("h_" + d, 0));
        try {
            if (Build.VERSION.SDK_INT >= 34) startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_HEALTH);
            else startForeground(ID, n);
        } catch (Exception e) {
            stopSelf();
            return START_NOT_STICKY;
        }
        if (!running) {
            sm = (SensorManager) getSystemService(SENSOR_SERVICE);
            Sensor s = sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER);
            if (s != null) sm.registerListener(this, s, SensorManager.SENSOR_DELAY_UI);
        }
        running = true;
        return START_STICKY;
    }

    @Override
    public void onDestroy() {
        running = false;
        if (sm != null) sm.unregisterListener(this);
        super.onDestroy();
    }

    @Override
    public void onSensorChanged(SensorEvent e) {
        long c = (long) e.values[0];
        String d = today();
        String sd = p.getString("day", "");
        long base = p.getLong("base", -1);
        long last = p.getLong("last", -1);
        int acc = p.getInt("acc", 0);
        if (!d.equals(sd)) {
            acc = 0;
            base = (last >= 0 && c >= last && c - last < 3000) ? last : c;
        } else if (c < last) {
            acc += (int) Math.max(0, last - base);
            base = 0;
        } else if (base < 0) {
            base = c;
        }
        int steps = acc + (int) (c - base);
        p.edit().putString("day", d).putLong("base", base).putLong("last", c)
                .putInt("acc", acc).putInt("h_" + d, steps).apply();
        long t = System.currentTimeMillis();
        if (steps != shown && t - lastNotify > 2500) {
            lastNotify = t;
            shown = steps;
            ((NotificationManager) getSystemService(NOTIFICATION_SERVICE)).notify(ID, build(steps));
        }
    }

    @Override
    public void onAccuracyChanged(Sensor s, int a) {
    }

    Notification build(int steps) {
        int goal = p.getInt("goal", 8000);
        PendingIntent pi = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26
                ? new Notification.Builder(this, CH) : new Notification.Builder(this);
        b.setSmallIcon(R.drawable.ic_stat)
                .setContentTitle("👟 " + String.format(Locale.US, "%,d", steps) + " steps")
                .setContentText(String.format(Locale.US, "%.2f km · %d kcal · Goal %d",
                        steps * 0.00075, Math.round(steps * 0.04), goal))
                .setProgress(goal, Math.min(steps, goal), false)
                .setContentIntent(pi)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false);
        if (Build.VERSION.SDK_INT < 26) b.setPriority(Notification.PRIORITY_LOW);
        return b.build();
    }
}
RUDRA_EOF
mkdir -p app/src/main/res/values
cat > app/src/main/res/values/strings.xml <<'RUDRA_EOF'
<resources>
    <string name="app_name">Rudra Diet &amp; workout Plan</string>
</resources>
RUDRA_EOF
mkdir -p app/src/main/res/drawable
cat > app/src/main/res/drawable/ic_stat.xml <<'RUDRA_EOF'
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp"
    android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFF"
        android:pathData="M8,3c1.7,0 2.5,2 2.5,4.5S9.7,12 8,12 5.5,10 5.5,7.5 6.3,3 8,3zM8,13.5c1.3,0 2,1 2,2.3S9.3,19 8,19s-2,-1 -2,-2.3 0.7,-3.2 2,-3.2zM16,6c1.7,0 2.5,2 2.5,4.5S17.7,15 16,15s-2.5,-2 -2.5,-4.5S14.3,6 16,6zM16,16.5c1.3,0 2,1 2,2.3S17.3,22 16,22s-2,-1 -2,-2.3 0.7,-2.3 2,-2.3z"/>
</vector>
RUDRA_EOF
mkdir -p app/src/main/res/drawable
cat > app/src/main/res/drawable/ic_launcher.xml <<'RUDRA_EOF'
<?xml version="1.0" encoding="utf-8"?>
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp" android:height="108dp"
    android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#0D3A28" android:pathData="M0,0h108v108h-108z"/>
    <path android:fillColor="#00000000" android:strokeColor="#ECC85F" android:strokeWidth="5"
        android:pathData="M54,54m-38,0a38,38 0 1,0 76,0a38,38 0 1,0 -76,0"/>
    <path android:fillColor="#F6E3A1" android:fillType="evenOdd"
        android:pathData="M38,30h16c9,0 15,5 15,12.5c0,5.5 -3.5,9.5 -8.5,11.3L72,78h-10l-9.5,-20H46v20h-8z M46,37v14h8c4.5,0 7,-2.5 7,-7s-2.5,-7 -7,-7z"/>
</vector>
RUDRA_EOF
echo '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' | base64 -d > app/debug.p12
mkdir -p app/src/main/assets
cp index.html app/src/main/assets/index.html
echo "Project files ready"
