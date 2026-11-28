package com.sovereignstudio.card29.nearby;

import androidx.annotation.NonNull;

import com.google.android.gms.nearby.Nearby;
import com.google.android.gms.nearby.connection.AdvertisingOptions;
import com.google.android.gms.nearby.connection.ConnectionInfo;
import com.google.android.gms.nearby.connection.ConnectionLifecycleCallback;
import com.google.android.gms.nearby.connection.ConnectionResolution;
import com.google.android.gms.nearby.connection.ConnectionsClient;
import com.google.android.gms.nearby.connection.DiscoveredEndpointInfo;
import com.google.android.gms.nearby.connection.DiscoveryOptions;
import com.google.android.gms.nearby.connection.EndpointDiscoveryCallback;
import com.google.android.gms.nearby.connection.Payload;
import com.google.android.gms.nearby.connection.PayloadCallback;
import com.google.android.gms.nearby.connection.PayloadTransferUpdate;
import com.google.android.gms.nearby.connection.Strategy;

import org.godotengine.godot.Dictionary;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.HashSet;
import java.util.Set;

/**
 * Godot 4 Android plugin wrapping Google Nearby Connections (P2P_STAR strategy).
 * Supports Bluetooth / BLE / Wi-Fi Direct / Wi-Fi Aware automatically.
 */
public class NearbyConnectionsPlugin extends GodotPlugin {

    private ConnectionsClient client;

    public NearbyConnectionsPlugin(Godot godot) {
        super(godot);
    }

    @NonNull
    @Override
    public String getPluginName() {
        return "NearbyConnections";
    }

    @NonNull
    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("endpoint_found", String.class, String.class, String.class));
        signals.add(new SignalInfo("endpoint_lost", String.class));
        signals.add(new SignalInfo("connection_initiated", String.class, Dictionary.class));
        signals.add(new SignalInfo("connection_result", String.class, Integer.class));
        signals.add(new SignalInfo("disconnected", String.class));
        signals.add(new SignalInfo("payload_received", String.class, byte[].class));
        return signals;
    }

    private ConnectionsClient getClient() {
        if (client == null && getActivity() != null) {
            client = Nearby.getConnectionsClient(getActivity());
        }
        return client;
    }

    private final PayloadCallback payloadCallback = new PayloadCallback() {
        @Override
        public void onPayloadReceived(@NonNull String endpointId, @NonNull Payload payload) {
            if (payload.getType() == Payload.Type.BYTES && payload.asBytes() != null) {
                emitSignal("payload_received", endpointId, payload.asBytes());
            }
        }

        @Override
        public void onPayloadTransferUpdate(@NonNull String endpointId, @NonNull PayloadTransferUpdate update) {}
    };

    private final ConnectionLifecycleCallback connectionLifecycleCallback = new ConnectionLifecycleCallback() {
        @Override
        public void onConnectionInitiated(@NonNull String endpointId, @NonNull ConnectionInfo info) {
            Dictionary d = new Dictionary();
            d.put("endpoint_name", info.getEndpointName());
            d.put("is_incoming", info.isIncomingConnection());
            emitSignal("connection_initiated", endpointId, d);
        }

        @Override
        public void onConnectionResult(@NonNull String endpointId, @NonNull ConnectionResolution result) {
            emitSignal("connection_result", endpointId, result.getStatus().getStatusCode());
        }

        @Override
        public void onDisconnected(@NonNull String endpointId) {
            emitSignal("disconnected", endpointId);
        }
    };

    @UsedByGodot
    public void startAdvertising(String localName, String serviceId, int strategyCode) {
        ConnectionsClient c = getClient();
        if (c == null) return;
        Strategy strategy = Strategy.P2P_STAR;
        AdvertisingOptions opts = new AdvertisingOptions.Builder().setStrategy(strategy).build();
        c.startAdvertising(localName, serviceId, connectionLifecycleCallback, opts);
    }

    @UsedByGodot
    public void stopAdvertising() {
        ConnectionsClient c = getClient();
        if (c != null) c.stopAdvertising();
    }

    @UsedByGodot
    public void startDiscovery(String serviceId, int strategyCode) {
        ConnectionsClient c = getClient();
        if (c == null) return;
        DiscoveryOptions opts = new DiscoveryOptions.Builder().setStrategy(Strategy.P2P_STAR).build();
        c.startDiscovery(serviceId, new EndpointDiscoveryCallback() {
            @Override
            public void onEndpointFound(@NonNull String endpointId, @NonNull DiscoveredEndpointInfo info) {
                emitSignal("endpoint_found", endpointId, info.getEndpointName(), info.getServiceId());
            }

            @Override
            public void onEndpointLost(@NonNull String endpointId) {
                emitSignal("endpoint_lost", endpointId);
            }
        }, opts);
    }

    @UsedByGodot
    public void stopDiscovery() {
        ConnectionsClient c = getClient();
        if (c != null) c.stopDiscovery();
    }

    @UsedByGodot
    public void requestConnection(String localName, String endpointId) {
        ConnectionsClient c = getClient();
        if (c != null) {
            c.requestConnection(localName, endpointId, connectionLifecycleCallback);
        }
    }

    @UsedByGodot
    public void acceptConnection(String endpointId) {
        ConnectionsClient c = getClient();
        if (c != null) {
            c.acceptConnection(endpointId, payloadCallback);
        }
    }

    @UsedByGodot
    public void disconnectFromEndpoint(String endpointId) {
        ConnectionsClient c = getClient();
        if (c != null) {
            c.disconnectFromEndpoint(endpointId);
        }
    }

    @UsedByGodot
    public void sendPayload(String endpointId, byte[] bytes) {
        ConnectionsClient c = getClient();
        if (c != null) {
            c.sendPayload(endpointId, Payload.fromBytes(bytes));
        }
    }
}
