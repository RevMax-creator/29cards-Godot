package com.sovereignstudio.card29.wifidirect;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.net.wifi.p2p.WifiP2pConfig;
import android.net.wifi.p2p.WifiP2pDevice;
import android.net.wifi.p2p.WifiP2pDeviceList;
import android.net.wifi.p2p.WifiP2pInfo;
import android.net.wifi.p2p.WifiP2pManager;
import android.os.Looper;

import androidx.annotation.NonNull;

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
 * Godot 4 Android plugin wrapping WifiP2pManager for Wi-Fi Direct P2P.
 * Group Owner runs the ENet server; clients connect to the GO IP.
 */
public class WifiDirectPlugin extends GodotPlugin {

    private WifiP2pManager manager;
    private WifiP2pManager.Channel channel;
    private BroadcastReceiver receiver;
    private boolean receiverRegistered = false;

    public WifiDirectPlugin(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "WifiDirect";
    }

    @NonNull
    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("peers_discovered", Object[].class));
        signals.add(new SignalInfo("connection_info", Boolean.class, String.class, Object[].class));
        signals.add(new SignalInfo("wifi_direct_error", String.class));
        return signals;
    }

    private void ensureInitialized() {
        if (manager != null || getActivity() == null) return;
        Context ctx = getActivity().getApplicationContext();
        manager = (WifiP2pManager) ctx.getSystemService(Context.WIFI_P2P_SERVICE);
        if (manager != null) {
            channel = manager.initialize(ctx, Looper.getMainLooper(), null);
        }
        if (!receiverRegistered && manager != null) {
            IntentFilter filter = new IntentFilter();
            filter.addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION);
            filter.addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION);
            receiver = new BroadcastReceiver() {
                @Override
                public void onReceive(Context context, Intent intent) {
                    String action = intent.getAction();
                    if (WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION.equals(action)) {
                        requestPeers();
                    } else if (WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION.equals(action)) {
                        requestConnectionInfo();
                    }
                }
            };
            ctx.registerReceiver(receiver, filter);
            receiverRegistered = true;
        }
    }

    @UsedByGodot
    public void discoverPeers() {
        ensureInitialized();
        if (manager == null || channel == null) {
            emitSignal("wifi_direct_error", "WIFI_P2P_UNAVAILABLE");
            return;
        }
        try {
            manager.discoverPeers(channel, new WifiP2pManager.ActionListener() {
                @Override public void onSuccess() {}
                @Override public void onFailure(int reason) {
                    emitSignal("wifi_direct_error", "DISCOVER_FAILED_" + reason);
                }
            });
        } catch (SecurityException se) {
            emitSignal("wifi_direct_error", "PERMISSION_DENIED");
        }
    }

    @UsedByGodot
    public void stopDiscovery() {
        if (manager != null && channel != null) {
            manager.stopPeerDiscovery(channel, null);
        }
    }

    @UsedByGodot
    public void createGroup() {
        ensureInitialized();
        if (manager == null || channel == null) {
            emitSignal("wifi_direct_error", "WIFI_P2P_UNAVAILABLE");
            return;
        }
        try {
            manager.createGroup(channel, new WifiP2pManager.ActionListener() {
                @Override public void onSuccess() {
                    requestConnectionInfo();
                }
                @Override public void onFailure(int reason) {
                    emitSignal("wifi_direct_error", "CREATE_GROUP_FAILED_" + reason);
                }
            });
        } catch (SecurityException se) {
            emitSignal("wifi_direct_error", "PERMISSION_DENIED");
        }
    }

    @UsedByGodot
    public void removeGroup() {
        if (manager != null && channel != null) {
            manager.removeGroup(channel, null);
        }
        if (receiverRegistered && getActivity() != null && receiver != null) {
            try {
                getActivity().getApplicationContext().unregisterReceiver(receiver);
            } catch (IllegalArgumentException ignored) {}
            receiverRegistered = false;
        }
    }

    @UsedByGodot
    public void connectToPeer(String macAddress) {
        ensureInitialized();
        if (manager == null || channel == null) {
            emitSignal("wifi_direct_error", "WIFI_P2P_UNAVAILABLE");
            return;
        }
        WifiP2pConfig config = new WifiP2pConfig();
        config.deviceAddress = macAddress;
        config.groupOwnerIntent = 0; // Client prefers not to be Group Owner
        try {
            manager.connect(channel, config, new WifiP2pManager.ActionListener() {
                @Override public void onSuccess() {}
                @Override public void onFailure(int reason) {
                    emitSignal("wifi_direct_error", "CONNECT_FAILED_" + reason);
                }
            });
        } catch (SecurityException se) {
            emitSignal("wifi_direct_error", "PERMISSION_DENIED");
        }
    }

    private void requestPeers() {
        if (manager == null || channel == null) return;
        try {
            manager.requestPeers(channel, (WifiP2pDeviceList peerList) -> {
                List<Dictionary> out = new ArrayList<>();
                for (WifiP2pDevice dev : peerList.getDeviceList()) {
                    Dictionary d = new Dictionary();
                    d.put("device_name", dev.deviceName != null ? dev.deviceName : "Unknown");
                    d.put("device_address", dev.deviceAddress != null ? dev.deviceAddress : "");
                    out.add(d);
                }
                emitSignal("peers_discovered", (Object) out.toArray(new Object[0]));
            });
        } catch (SecurityException se) {
            emitSignal("wifi_direct_error", "PERMISSION_DENIED");
        }
    }

    private void requestConnectionInfo() {
        if (manager == null || channel == null) return;
        manager.requestConnectionInfo(channel, (WifiP2pInfo info) -> {
            if (info != null && info.groupFormed) {
                String goIp = info.groupOwnerAddress != null ? info.groupOwnerAddress.getHostAddress() : "";
                emitSignal("connection_info", info.isGroupOwner, goIp != null ? goIp : "", new Object[0]);
            }
        });
    }
}
