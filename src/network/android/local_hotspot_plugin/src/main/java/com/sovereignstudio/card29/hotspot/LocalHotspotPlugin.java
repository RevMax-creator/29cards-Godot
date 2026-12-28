package com.sovereignstudio.card29.hotspot;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.pm.PackageManager;
import android.location.LocationManager;
import android.net.ConnectivityManager;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.RouteInfo;
import android.net.wifi.SoftApConfiguration;
import android.net.wifi.WifiConfiguration;
import android.net.wifi.WifiManager;
import android.net.wifi.WifiNetworkSpecifier;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.net.Inet4Address;
import java.net.InetAddress;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * Local-only Wi-Fi hotspot bridge for 29 Cards.
 *
 * Host: {@link #startHotspot()} creates an Android local-only hotspot (no
 * internet sharing, no mobile data used) and reports its name and password.
 * The game then runs its ENet server on it.
 *
 * Players: {@link #joinHotspot(String, String)} asks Android to connect to that
 * hotspot (the system shows a confirmation), routes the game's traffic through
 * it and reports the host's address for ENet.
 *
 * Godot singleton name: "LocalHotspot".
 */
public class LocalHotspotPlugin extends GodotPlugin {
    private static final String TAG = "Card29Hotspot";
    private static final int PERMISSION_REQUEST = 29102;

    private WifiManager.LocalOnlyHotspotReservation reservation;
    private ConnectivityManager.NetworkCallback joinCallback;
    private Runnable pendingAction;

    public LocalHotspotPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "LocalHotspot";
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("hotspot_started", String.class, String.class));
        signals.add(new SignalInfo("hotspot_failed", String.class));
        signals.add(new SignalInfo("hotspot_stopped"));
        signals.add(new SignalInfo("hotspot_joined", String.class));
        signals.add(new SignalInfo("hotspot_join_failed", String.class));
        return signals;
    }

    // ── Host ─────────────────────────────────────────────────────────────────

    @UsedByGodot
    public void startHotspot() {
        withPermissions(() -> {
            if (reservation != null) {
                reportReservation(reservation);
                return;
            }
            if (Build.VERSION.SDK_INT < 26) {
                emitOnGodot("hotspot_failed", "Creating a hotspot from the game needs Android 8 or newer. Turn on your phone's hotspot in Settings instead.");
                return;
            }
            Context ctx = getActivity().getApplicationContext();
            if (Build.VERSION.SDK_INT < 33 && !locationOn(ctx)) {
                emitOnGodot("hotspot_failed", "Turn on Location to create a hotspot");
                return;
            }
            WifiManager wifi = (WifiManager) ctx.getSystemService(Context.WIFI_SERVICE);
            try {
                wifi.startLocalOnlyHotspot(new WifiManager.LocalOnlyHotspotCallback() {
                    @Override
                    public void onStarted(WifiManager.LocalOnlyHotspotReservation r) {
                        reservation = r;
                        reportReservation(r);
                    }

                    @Override
                    public void onStopped() {
                        reservation = null;
                        emitOnGodot("hotspot_stopped");
                    }

                    @Override
                    public void onFailed(int reason) {
                        reservation = null;
                        emitOnGodot("hotspot_failed", failureText(reason));
                    }
                }, new Handler(Looper.getMainLooper()));
            } catch (SecurityException e) {
                emitOnGodot("hotspot_failed", "Permission denied");
            } catch (IllegalStateException e) {
                emitOnGodot("hotspot_failed", "A hotspot is already running on this phone");
            }
        }, "hotspot_failed");
    }

    @UsedByGodot
    public void stopHotspot() {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> {
            if (reservation != null) {
                reservation.close();
                reservation = null;
            }
        });
    }

    /** This phone's address on its own hotspot (empty if unknown). */
    @UsedByGodot
    public String getHotspotAddress() {
        try {
            for (java.net.NetworkInterface nif : java.util.Collections.list(java.net.NetworkInterface.getNetworkInterfaces())) {
                String name = nif.getName();
                if (!nif.isUp() || nif.isLoopback() || name == null) {
                    continue;
                }
                if (!(name.startsWith("ap") || name.startsWith("swlan") || name.startsWith("softap") || name.startsWith("wlan1"))) {
                    continue;
                }
                for (InetAddress a : java.util.Collections.list(nif.getInetAddresses())) {
                    if (a instanceof Inet4Address && !a.isLoopbackAddress()) {
                        return a.getHostAddress();
                    }
                }
            }
        } catch (Exception e) {
            Log.w(TAG, "Could not read hotspot address", e);
        }
        return "";
    }

    @android.annotation.TargetApi(26)
    private void reportReservation(WifiManager.LocalOnlyHotspotReservation r) {
        String ssid = "";
        String pass = "";
        if (Build.VERSION.SDK_INT >= 30) {
            SoftApConfiguration conf = r.getSoftApConfiguration();
            if (Build.VERSION.SDK_INT >= 33 && conf.getWifiSsid() != null) {
                ssid = conf.getWifiSsid().toString();
            } else if (conf.getSsid() != null) {
                ssid = conf.getSsid();
            }
            pass = conf.getPassphrase() == null ? "" : conf.getPassphrase();
        } else {
            WifiConfiguration conf = r.getWifiConfiguration();
            if (conf != null) {
                ssid = conf.SSID == null ? "" : conf.SSID;
                pass = conf.preSharedKey == null ? "" : conf.preSharedKey;
            }
        }
        emitOnGodot("hotspot_started", unquote(ssid), unquote(pass));
    }

    // ── Players ──────────────────────────────────────────────────────────────

    @UsedByGodot
    public void joinHotspot(String ssid, String passphrase) {
        withPermissions(() -> {
            leaveNetwork();
            Context ctx = getActivity().getApplicationContext();
            ConnectivityManager cm = (ConnectivityManager) ctx.getSystemService(Context.CONNECTIVITY_SERVICE);
            if (Build.VERSION.SDK_INT >= 29) {
                WifiNetworkSpecifier.Builder spec = new WifiNetworkSpecifier.Builder().setSsid(ssid);
                if (passphrase != null && !passphrase.isEmpty()) {
                    spec.setWpa2Passphrase(passphrase);
                }
                NetworkRequest request = new NetworkRequest.Builder()
                        .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                        .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                        .setNetworkSpecifier(spec.build())
                        .build();
                joinCallback = new ConnectivityManager.NetworkCallback() {
                    @Override
                    public void onAvailable(Network network) {
                        // Send the game's sockets through the hotspot.
                        cm.bindProcessToNetwork(network);
                        emitOnGodot("hotspot_joined", gatewayOf(cm, network));
                    }

                    @Override
                    public void onUnavailable() {
                        emitOnGodot("hotspot_join_failed", "Could not join \"" + ssid + "\". Check the name and password.");
                    }

                    @Override
                    public void onLost(Network network) {
                        cm.bindProcessToNetwork(null);
                    }
                };
                cm.requestNetwork(request, joinCallback, 60000);
            } else {
                joinLegacy(ctx, ssid, passphrase);
            }
        }, "hotspot_join_failed");
    }

    @UsedByGodot
    public void leaveHotspot() {
        Activity activity = getActivity();
        if (activity != null) {
            activity.runOnUiThread(this::leaveNetwork);
        }
    }

    @SuppressWarnings("deprecation")
    private void joinLegacy(Context ctx, String ssid, String passphrase) {
        WifiManager wifi = (WifiManager) ctx.getSystemService(Context.WIFI_SERVICE);
        if (!wifi.isWifiEnabled()) {
            wifi.setWifiEnabled(true);
        }
        WifiConfiguration conf = new WifiConfiguration();
        conf.SSID = "\"" + ssid + "\"";
        if (passphrase == null || passphrase.isEmpty()) {
            conf.allowedKeyManagement.set(WifiConfiguration.KeyMgmt.NONE);
        } else {
            conf.preSharedKey = "\"" + passphrase + "\"";
        }
        int id = wifi.addNetwork(conf);
        if (id < 0 || !wifi.enableNetwork(id, true)) {
            emitOnGodot("hotspot_join_failed", "Could not join \"" + ssid + "\". Join it in Wi-Fi settings, then tap Scan.");
            return;
        }
        // Give Wi-Fi a moment to associate, then report the gateway.
        new Handler(Looper.getMainLooper()).postDelayed(() -> {
            int gw = wifi.getDhcpInfo() == null ? 0 : wifi.getDhcpInfo().gateway;
            String ip = gw == 0 ? "" : ((gw & 0xff) + "." + ((gw >> 8) & 0xff) + "." + ((gw >> 16) & 0xff) + "." + ((gw >> 24) & 0xff));
            emitOnGodot("hotspot_joined", ip);
        }, 6000);
    }

    private void leaveNetwork() {
        Context ctx = getActivity().getApplicationContext();
        ConnectivityManager cm = (ConnectivityManager) ctx.getSystemService(Context.CONNECTIVITY_SERVICE);
        cm.bindProcessToNetwork(null);
        if (joinCallback != null) {
            try {
                cm.unregisterNetworkCallback(joinCallback);
            } catch (IllegalArgumentException ignored) {
            }
            joinCallback = null;
        }
    }

    private static String gatewayOf(ConnectivityManager cm, Network network) {
        LinkProperties lp = cm.getLinkProperties(network);
        if (lp != null) {
            for (RouteInfo route : lp.getRoutes()) {
                InetAddress gw = route.getGateway();
                if (gw instanceof Inet4Address && !gw.isAnyLocalAddress()) {
                    return gw.getHostAddress();
                }
            }
            // No gateway route: assume the hotspot owner is .1 of our subnet.
            for (android.net.LinkAddress la : lp.getLinkAddresses()) {
                if (la.getAddress() instanceof Inet4Address) {
                    byte[] b = la.getAddress().getAddress();
                    return (b[0] & 0xff) + "." + (b[1] & 0xff) + "." + (b[2] & 0xff) + ".1";
                }
            }
        }
        return "";
    }

    // ── Permissions ──────────────────────────────────────────────────────────

    private void withPermissions(Runnable action, String failureSignal) {
        Activity activity = getActivity();
        if (activity == null) {
            return;
        }
        activity.runOnUiThread(() -> {
            String[] missing = missingPermissions();
            if (missing.length > 0) {
                pendingAction = action;
                activity.requestPermissions(missing, PERMISSION_REQUEST);
                return;
            }
            try {
                action.run();
            } catch (SecurityException e) {
                emitOnGodot(failureSignal, "Permission denied");
            }
        });
    }

    @Override
    public void onMainRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        if (requestCode != PERMISSION_REQUEST) {
            return;
        }
        Runnable action = pendingAction;
        pendingAction = null;
        if (missingPermissions().length > 0) {
            emitOnGodot("hotspot_failed", "Allow \"Nearby devices\" (or Location) for 29 Cards to use the hotspot");
            return;
        }
        if (action != null) {
            withPermissions(action, "hotspot_failed");
        }
    }

    private String[] missingPermissions() {
        List<String> missing = new ArrayList<>();
        String p = Build.VERSION.SDK_INT >= 33 ? Manifest.permission.NEARBY_WIFI_DEVICES : Manifest.permission.ACCESS_FINE_LOCATION;
        if (getActivity().checkSelfPermission(p) != PackageManager.PERMISSION_GRANTED) {
            missing.add(p);
        }
        return missing.toArray(new String[0]);
    }

    private static boolean locationOn(Context ctx) {
        if (Build.VERSION.SDK_INT < 28) {
            return true;
        }
        LocationManager lm = (LocationManager) ctx.getSystemService(Context.LOCATION_SERVICE);
        return lm == null || lm.isLocationEnabled();
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    private static String failureText(int reason) {
        switch (reason) {
            case WifiManager.LocalOnlyHotspotCallback.ERROR_INCOMPATIBLE_MODE:
                return "Turn off your phone's personal hotspot and try again";
            case WifiManager.LocalOnlyHotspotCallback.ERROR_TETHERING_DISALLOWED:
                return "Hotspots are blocked on this phone";
            case WifiManager.LocalOnlyHotspotCallback.ERROR_NO_CHANNEL:
                return "No free Wi-Fi channel, try again";
            default:
                return "Android error " + reason;
        }
    }

    private static String unquote(String s) {
        if (s != null && s.length() >= 2 && s.startsWith("\"") && s.endsWith("\"")) {
            return s.substring(1, s.length() - 1);
        }
        return s == null ? "" : s;
    }

    @Override
    public void onMainDestroy() {
        if (reservation != null) {
            reservation.close();
            reservation = null;
        }
        if (getActivity() != null) {
            leaveNetwork();
        }
    }

    private void emitOnGodot(String signal, Object... args) {
        runOnRenderThread(() -> emitSignal(signal, args));
    }
}
