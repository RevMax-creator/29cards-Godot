package com.sovereignstudio.card29.hotspot;

import android.content.Context;
import android.net.wifi.WifiConfiguration;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.HashSet;
import java.util.Set;

/**
 * Godot 4 Android plugin wrapping Android 8+ WifiManager.startLocalOnlyHotspot().
 * Exposes startHotspot() / stopHotspot() and emits hotspot_started(ssid, passphrase)
 * or hotspot_failed(reason).
 */
public class LocalHotspotPlugin extends GodotPlugin {

    private WifiManager.LocalOnlyHotspotReservation reservation;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    public LocalHotspotPlugin(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "LocalHotspot";
    }

    @NonNull
    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("hotspot_started", String.class, String.class));
        signals.add(new SignalInfo("hotspot_failed", String.class));
        return signals;
    }

    @UsedByGodot
    public void startHotspot() {
        if (getActivity() == null) {
            emitSignal("hotspot_failed", "NO_ACTIVITY");
            return;
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            emitSignal("hotspot_failed", "ANDROID_O_REQUIRED");
            return;
        }
        WifiManager wifiManager = (WifiManager) getActivity()
                .getApplicationContext()
                .getSystemService(Context.WIFI_SERVICE);
        if (wifiManager == null) {
            emitSignal("hotspot_failed", "NO_WIFI_MANAGER");
            return;
        }

        try {
            wifiManager.startLocalOnlyHotspot(new WifiManager.LocalOnlyHotspotCallback() {
                @Override
                public void onStarted(WifiManager.LocalOnlyHotspotReservation res) {
                    reservation = res;
                    String ssid = "";
                    String passphrase = "";
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && res.getSoftApConfiguration() != null) {
                        ssid = String.valueOf(res.getSoftApConfiguration().getSsid());
                        passphrase = String.valueOf(res.getSoftApConfiguration().getPassphrase());
                    } else {
                        @SuppressWarnings("deprecation")
                        WifiConfiguration cfg = res.getWifiConfiguration();
                        if (cfg != null) {
                            ssid = cfg.SSID != null ? cfg.SSID : "";
                            passphrase = cfg.preSharedKey != null ? cfg.preSharedKey : "";
                        }
                    }
                    emitSignal("hotspot_started", ssid, passphrase);
                }

                @Override
                public void onStopped() {
                    reservation = null;
                }

                @Override
                public void onFailed(int reason) {
                    emitSignal("hotspot_failed", "ERROR_CODE_" + reason);
                }
            }, mainHandler);
        } catch (SecurityException se) {
            emitSignal("hotspot_failed", "PERMISSION_DENIED: " + se.getMessage());
        }
    }

    @UsedByGodot
    public void stopHotspot() {
        if (reservation != null) {
            reservation.close();
            reservation = null;
        }
    }
}
