package com.sovereignstudio.card29.nearby;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.os.Build;
import android.util.Log;

import com.google.android.gms.common.ConnectionResult;
import com.google.android.gms.common.GoogleApiAvailability;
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

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Google Nearby Connections bridge for 29 Cards (Bluetooth / BLE / Wi-Fi,
 * no internet or shared network needed).
 *
 * Godot singleton name: "NearbyConnections".
 */
public class NearbyConnectionsPlugin extends GodotPlugin {
    private static final String TAG = "Card29Nearby";
    private static final int PERMISSION_REQUEST = 29103;
    /** Larger messages are sent as stream payloads. */
    private static final int MAX_BYTES = ConnectionsClient.MAX_BYTES_DATA_SIZE;

    private ConnectionsClient client;
    private Runnable pendingAction;
    /** Incoming stream payloads waiting to finish, by payload id. */
    private final Map<Long, Payload> incomingStreams = new HashMap<>();
    private final Map<Long, String> incomingStreamSender = new HashMap<>();

    public NearbyConnectionsPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "NearbyConnections";
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        Set<SignalInfo> signals = new HashSet<>();
        signals.add(new SignalInfo("endpoint_found", String.class, String.class, String.class));
        signals.add(new SignalInfo("endpoint_lost", String.class));
        signals.add(new SignalInfo("connection_initiated", String.class, Dictionary.class));
        signals.add(new SignalInfo("connection_result", String.class, Integer.class));
        signals.add(new SignalInfo("disconnected", String.class));
        signals.add(new SignalInfo("payload_received", String.class, byte[].class));
        signals.add(new SignalInfo("nearby_error", String.class));
        return signals;
    }

    // ── Methods called from GDScript ─────────────────────────────────────────

    @UsedByGodot
    public void startAdvertising(String name, String serviceId, int strategy) {
        withReadyClient(() -> client.startAdvertising(
                name, serviceId, lifecycle,
                new AdvertisingOptions.Builder().setStrategy(toStrategy(strategy)).build())
                .addOnFailureListener(e -> emitError("Could not open the table: " + e.getMessage())));
    }

    @UsedByGodot
    public void stopAdvertising() {
        if (client != null) {
            client.stopAdvertising();
        }
    }

    @UsedByGodot
    public void startDiscovery(String serviceId, int strategy) {
        withReadyClient(() -> client.startDiscovery(
                serviceId, discovery,
                new DiscoveryOptions.Builder().setStrategy(toStrategy(strategy)).build())
                .addOnFailureListener(e -> emitError("Could not search for tables: " + e.getMessage())));
    }

    @UsedByGodot
    public void stopDiscovery() {
        if (client != null) {
            client.stopDiscovery();
        }
    }

    @UsedByGodot
    public void requestConnection(String name, String endpointId) {
        withReadyClient(() -> client.requestConnection(name, endpointId, lifecycle)
                .addOnFailureListener(e -> {
                    emitError("Could not reach the table: " + e.getMessage());
                    emitOnGodot("connection_result", endpointId, -1);
                }));
    }

    @UsedByGodot
    public void acceptConnection(String endpointId) {
        if (client != null) {
            client.acceptConnection(endpointId, payloads)
                    .addOnFailureListener(e -> emitError("Could not accept player: " + e.getMessage()));
        }
    }

    @UsedByGodot
    public void disconnectFromEndpoint(String endpointId) {
        if (client != null) {
            client.disconnectFromEndpoint(endpointId);
        }
    }

    @UsedByGodot
    public void stopAllEndpoints() {
        if (client != null) {
            client.stopAllEndpoints();
        }
    }

    @UsedByGodot
    public void sendPayload(String endpointId, byte[] data) {
        if (client == null || data == null) {
            return;
        }
        Payload payload = data.length <= MAX_BYTES
                ? Payload.fromBytes(data)
                : Payload.fromStream(new ByteArrayInputStream(data));
        client.sendPayload(endpointId, payload)
                .addOnFailureListener(e -> Log.w(TAG, "send failed: " + e.getMessage()));
    }

    // ── Callbacks from Nearby ────────────────────────────────────────────────

    private final EndpointDiscoveryCallback discovery = new EndpointDiscoveryCallback() {
        @Override
        public void onEndpointFound(String endpointId, DiscoveredEndpointInfo info) {
            emitOnGodot("endpoint_found", endpointId, info.getEndpointName(), info.getServiceId());
        }

        @Override
        public void onEndpointLost(String endpointId) {
            emitOnGodot("endpoint_lost", endpointId);
        }
    };

    private final ConnectionLifecycleCallback lifecycle = new ConnectionLifecycleCallback() {
        @Override
        public void onConnectionInitiated(String endpointId, ConnectionInfo info) {
            Dictionary d = new Dictionary();
            d.put("endpoint_name", info.getEndpointName());
            d.put("authentication_digits", info.getAuthenticationDigits());
            d.put("is_incoming", info.isIncomingConnection());
            emitOnGodot("connection_initiated", endpointId, d);
        }

        @Override
        public void onConnectionResult(String endpointId, ConnectionResolution result) {
            int code = result.getStatus().getStatusCode();
            emitOnGodot("connection_result", endpointId, code);
        }

        @Override
        public void onDisconnected(String endpointId) {
            emitOnGodot("disconnected", endpointId);
        }
    };

    private final PayloadCallback payloads = new PayloadCallback() {
        @Override
        public void onPayloadReceived(String endpointId, Payload payload) {
            if (payload.getType() == Payload.Type.BYTES) {
                emitOnGodot("payload_received", endpointId, payload.asBytes());
            } else if (payload.getType() == Payload.Type.STREAM) {
                incomingStreams.put(payload.getId(), payload);
                incomingStreamSender.put(payload.getId(), endpointId);
            }
        }

        @Override
        public void onPayloadTransferUpdate(String endpointId, PayloadTransferUpdate update) {
            long id = update.getPayloadId();
            Payload payload = incomingStreams.get(id);
            if (payload == null) {
                return;
            }
            if (update.getStatus() == PayloadTransferUpdate.Status.SUCCESS) {
                incomingStreams.remove(id);
                String sender = incomingStreamSender.remove(id);
                byte[] data = readStream(payload);
                if (data != null) {
                    emitOnGodot("payload_received", sender, data);
                }
            } else if (update.getStatus() == PayloadTransferUpdate.Status.FAILURE
                    || update.getStatus() == PayloadTransferUpdate.Status.CANCELED) {
                incomingStreams.remove(id);
                incomingStreamSender.remove(id);
            }
        }
    };

    // ── Setup and permissions ────────────────────────────────────────────────

    private void withReadyClient(Runnable action) {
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
            if (GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(activity) != ConnectionResult.SUCCESS) {
                emitError("Nearby play needs Google Play services on this phone");
                return;
            }
            if (client == null) {
                client = Nearby.getConnectionsClient(activity.getApplicationContext());
            }
            try {
                action.run();
            } catch (SecurityException e) {
                emitError("Nearby permission was denied");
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
            emitError("Allow \"Nearby devices\" (and Location on older phones) for 29 Cards to play nearby");
            return;
        }
        if (action != null) {
            withReadyClient(action);
        }
    }

    private String[] missingPermissions() {
        List<String> needed = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 31) {
            needed.add(Manifest.permission.BLUETOOTH_SCAN);
            needed.add(Manifest.permission.BLUETOOTH_ADVERTISE);
            needed.add(Manifest.permission.BLUETOOTH_CONNECT);
        }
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

    // ── Helpers ──────────────────────────────────────────────────────────────

    private static Strategy toStrategy(int value) {
        switch (value) {
            case 1: return Strategy.P2P_CLUSTER;
            case 3: return Strategy.P2P_POINT_TO_POINT;
            default: return Strategy.P2P_STAR;
        }
    }

    private static byte[] readStream(Payload payload) {
        Payload.Stream stream = payload.asStream();
        if (stream == null) {
            return null;
        }
        try (InputStream in = stream.asInputStream(); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) {
                out.write(buf, 0, n);
            }
            return out.toByteArray();
        } catch (Exception e) {
            Log.w(TAG, "stream read failed", e);
            return null;
        }
    }

    private void emitError(String message) {
        Log.w(TAG, message);
        emitOnGodot("nearby_error", message);
    }

    private void emitOnGodot(String signal, Object... args) {
        runOnRenderThread(() -> emitSignal(signal, args));
    }

    @Override
    public void onMainDestroy() {
        if (client != null) {
            client.stopAdvertising();
            client.stopDiscovery();
            client.stopAllEndpoints();
        }
    }
}
