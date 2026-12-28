package com.sovereignstudio.card29.wifidirect;

import android.Manifest;
import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageManager;
import android.location.LocationManager;
import android.net.wifi.WifiManager;
import android.net.wifi.WpsInfo;
import android.net.wifi.p2p.WifiP2pConfig;
import android.net.wifi.p2p.WifiP2pDevice;
import android.net.wifi.p2p.WifiP2pDeviceList;
import android.net.wifi.p2p.WifiP2pInfo;
import android.net.wifi.p2p.WifiP2pManager;
import android.os.Build;
import android.os.Looper;
import android.util.Log;

import org.godotengine.godot.Dictionary;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * Wi-Fi Direct (WifiP2pManager) bridge for 29 Cards.
 *
 * The host creates an autonomous group and becomes Group Owner; the game then
 * runs its normal ENet server on the Wi-Fi Direct interface (the Group Owner is
 * always 192.168.49.1). Players discover Group Owners, connect to one, and once
 * the group is formed connect to it over ENet.
 *
 * Godot singleton name: "WifiDirect".
 */
public class WifiDirectPlugin extends GodotPlugin {
    private static final String TAG = "Card29WifiDirect";
    private static final int PERMISSION_REQUEST = 29101;

    private WifiP2pManager manager;
    private WifiP2pManager.Channel channel;
    private BroadcastReceiver receiver;
    private boolean receiverRegistered = false;
    private Runnable pendingAction = null;
    private String lastConnectionKey = "";

    public WifiDirectPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "WifiDirect";
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("peers_discovered", Object[].class));
        signals.add(new SignalInfo("connection_info", Boolean.class, String.class, Object[].class));
        signals.add(new SignalInfo("wifi_direct_error", String.class));
        signals.add(new SignalInfo("group_removed"));
        return signals;
    }

    // ── Methods called from GDScript ─────────────────────────────────────────

    @UsedByGodot
    public void discoverPeers() {
        withReadyP2p(() -> manager.discoverPeers(channel, listener("Could not search for Wi-Fi Direct hosts")));
    }

    @UsedByGodot
    public void stopDiscovery() {
        if (manager != null && channel != null) {
            manager.stopPeerDiscovery(channel, null);
        }
    }

    @UsedByGodot
    public void connectToPeer(String deviceAddress) {
        withReadyP2p(() -> {
            WifiP2pConfig config = new WifiP2pConfig();
            config.deviceAddress = deviceAddress;
            config.wps.setup = WpsInfo.PBC;
            config.groupOwnerIntent = 0; // the host is always the Group Owner
            manager.connect(channel, config, listener("Could not connect to the host"));
        });
    }

    @UsedByGodot
    public void createGroup() {
        withReadyP2p(() -> {
            lastConnectionKey = "";
            // Leave any old group first, then create a fresh one we own.
            manager.removeGroup(channel, new WifiP2pManager.ActionListener() {
                @Override public void onSuccess() { create(); }
                @Override public void onFailure(int reason) { create(); }
                private void create() {
                    manager.createGroup(channel, new WifiP2pManager.ActionListener() {
                        @Override public void onSuccess() {
                            // Stay discoverable so players can find this table.
                            manager.discoverPeers(channel, null);
                            requestConnectionInfo();
                        }
                        @Override public void onFailure(int reason) {
                            emitError("Could not create a Wi-Fi Direct table (" + reasonText(reason) + ")");
                        }
                    });
                }
            });
        });
    }

    @UsedByGodot
    public void removeGroup() {
        lastConnectionKey = "";
        if (manager == null || channel == null) {
            return;
        }
        manager.cancelConnect(channel, null);
        manager.stopPeerDiscovery(channel, null);
        manager.removeGroup(channel, new WifiP2pManager.ActionListener() {
            @Override public void onSuccess() { emitOnGodot("group_removed"); }
            @Override public void onFailure(int reason) { }
        });
    }

    // ── Setup, permissions and state ─────────────────────────────────────────

    private void withReadyP2p(Runnable action) {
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
            if (!ensureInitialised()) {
                return;
            }
            String blocker = environmentBlocker();
            if (blocker != null) {
                emitError(blocker);
                return;
            }
            try {
                action.run();
            } catch (SecurityException e) {
                emitError("Wi-Fi Direct permission was denied");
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
            emitError("Allow \"Nearby devices\" (or Location) for 29 Cards to use Wi-Fi Direct");
            return;
        }
        if (action != null) {
            withReadyP2p(action);
        }
    }

    private String[] missingPermissions() {
        List<String> needed = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 33) {
            needed.add(Manifest.permission.NEARBY_WIFI_DEVICES);
        } else {
            needed.add(Manifest.permission.ACCESS_FINE_LOCATION);
        }
        List<String> missing = new ArrayList<>();
        for (String p : needed) {
            if (getActivity().checkSelfPermission(p) != PackageManager.PERMISSION_GRANTED) {
                missing.add(p);
            }
        }
        return missing.toArray(new String[0]);
    }

    private String environmentBlocker() {
        Context ctx = getActivity().getApplicationContext();
        WifiManager wifi = (WifiManager) ctx.getSystemService(Context.WIFI_SERVICE);
        if (wifi != null && !wifi.isWifiEnabled()) {
            return "Turn on Wi-Fi to use Wi-Fi Direct";
        }
        if (Build.VERSION.SDK_INT < 33 && Build.VERSION.SDK_INT >= 28) {
            LocationManager lm = (LocationManager) ctx.getSystemService(Context.LOCATION_SERVICE);
            if (lm != null && !lm.isLocationEnabled()) {
                return "Turn on Location to search for Wi-Fi Direct tables";
            }
        }
        return null;
    }

    private boolean ensureInitialised() {
        if (manager != null && channel != null) {
            return true;
        }
        Activity activity = getActivity();
        if (!activity.getPackageManager().hasSystemFeature(PackageManager.FEATURE_WIFI_DIRECT)) {
            emitError("This phone does not support Wi-Fi Direct");
            return false;
        }
        manager = (WifiP2pManager) activity.getApplicationContext().getSystemService(Context.WIFI_P2P_SERVICE);
        if (manager == null) {
            emitError("Wi-Fi Direct is not available on this phone");
            return false;
        }
        channel = manager.initialize(activity.getApplicationContext(), Looper.getMainLooper(), () -> {
            channel = null;
            manager = null;
        });
        registerReceiver();
        return channel != null;
    }

    private void registerReceiver() {
        if (receiverRegistered) {
            return;
        }
        IntentFilter filter = new IntentFilter();
        filter.addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION);
        filter.addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION);
        filter.addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION);
        receiver = new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                String action = intent.getAction();
                if (WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION.equals(action)) {
                    requestPeers();
                } else if (WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION.equals(action)) {
                    requestConnectionInfo();
                } else if (WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION.equals(action)) {
                    int state = intent.getIntExtra(WifiP2pManager.EXTRA_WIFI_STATE, -1);
                    if (state == WifiP2pManager.WIFI_P2P_STATE_DISABLED) {
                        Log.i(TAG, "Wi-Fi Direct turned off");
                    }
                }
            }
        };
        Context ctx = getActivity().getApplicationContext();
        if (Build.VERSION.SDK_INT >= 33) {
            ctx.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED);
        } else {
            ctx.registerReceiver(receiver, filter);
        }
        receiverRegistered = true;
    }

    private void requestPeers() {
        if (manager == null || channel == null) {
            return;
        }
        try {
            manager.requestPeers(channel, (WifiP2pDeviceList list) -> {
                List<Object> found = new ArrayList<>();
                for (WifiP2pDevice d : list.getDeviceList()) {
                    // Only phones hosting a table (Group Owners) are rooms.
                    if (!d.isGroupOwner()) {
                        continue;
                    }
                    Dictionary entry = new Dictionary();
                    entry.put("device_name", d.deviceName == null || d.deviceName.isEmpty() ? d.deviceAddress : d.deviceName);
                    entry.put("device_address", d.deviceAddress);
                    found.add(entry);
                }
                emitOnGodot("peers_discovered", (Object) found.toArray());
            });
        } catch (SecurityException e) {
            emitError("Wi-Fi Direct permission was denied");
        }
    }

    private void requestConnectionInfo() {
        if (manager == null || channel == null) {
            return;
        }
        manager.requestConnectionInfo(channel, (WifiP2pInfo info) -> {
            if (info == null || !info.groupFormed || info.groupOwnerAddress == null) {
                lastConnectionKey = "";
                return;
            }
            String ip = info.groupOwnerAddress.getHostAddress();
            String key = info.isGroupOwner + "|" + ip;
            if (key.equals(lastConnectionKey)) {
                return; // already reported (new players joining re-send this)
            }
            lastConnectionKey = key;
            emitOnGodot("connection_info", info.isGroupOwner, ip, new Object[0]);
        });
    }

    @Override
    public void onMainDestroy() {
        if (receiverRegistered && getActivity() != null) {
            try {
                getActivity().getApplicationContext().unregisterReceiver(receiver);
            } catch (IllegalArgumentException ignored) {
            }
            receiverRegistered = false;
        }
        if (manager != null && channel != null) {
            manager.removeGroup(channel, null);
        }
    }

    // ── Helpers ──────────────────────────────────────────────────────────────

    private WifiP2pManager.ActionListener listener(String failureMessage) {
        return new WifiP2pManager.ActionListener() {
            @Override public void onSuccess() { }
            @Override public void onFailure(int reason) {
                emitError(failureMessage + " (" + reasonText(reason) + ")");
            }
        };
    }

    private static String reasonText(int reason) {
        switch (reason) {
            case WifiP2pManager.P2P_UNSUPPORTED: return "not supported";
            case WifiP2pManager.BUSY: return "Wi-Fi Direct is busy, try again";
            case WifiP2pManager.NO_SERVICE_REQUESTS: return "no service";
            default: return "error " + reason;
        }
    }

    private void emitError(String message) {
        Log.w(TAG, message);
        emitOnGodot("wifi_direct_error", message);
    }

    private void emitOnGodot(String signal, Object... args) {
        runOnRenderThread(() -> emitSignal(signal, args));
    }
}
