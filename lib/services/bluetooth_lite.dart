/// BluetoothConnect.java: Bluetooth clássico (serial/SPP) com os mesmos métodos e eventos do componente
/// BluetoothConnect do Sketchware Pro. Escrito do zero pelo Criador de Apps IA. Vai junto quando a tela usa.
library;

const bluetoothConnectJava = r'''package PKG;

import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothServerSocket;
import android.bluetooth.BluetoothSocket;
import android.content.Intent;
import android.os.Handler;
import android.os.Looper;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.UUID;

/** Bluetooth clássico (serial): preparar, conectar, enviar e receber texto. Uma conexão por vez, como no Sketchware. */
public class BluetoothConnect {
    public static final String DEFAULT_UUID = "00001101-0000-1000-8000-00805F9B34FB";
    public static final String STATE_NONE = "none";
    public static final String STATE_LISTEN = "listen";
    public static final String STATE_CONNECTING = "connecting";
    public static final String STATE_CONNECTED = "connected";

    public interface BluetoothConnectionListener {
        void onConnected(String tag, HashMap<String, Object> deviceData);

        void onDataReceived(String tag, byte[] data, int bytes);

        void onDataSent(String tag, byte[] data);

        void onConnectionError(String tag, String connectionState, String message);

        void onConnectionStopped(String tag);
    }

    private static volatile String state = STATE_NONE;
    private static BluetoothServerSocket server;
    private static BluetoothSocket socket;
    private static OutputStream out;
    private static final Handler ui = new Handler(Looper.getMainLooper());

    private final Activity activity;
    private final BluetoothAdapter adapter;

    public BluetoothConnect(Activity activity) {
        this.activity = activity;
        this.adapter = BluetoothAdapter.getDefaultAdapter();
    }

    public boolean isBluetoothEnabled() {
        return adapter != null;
    }

    public boolean isBluetoothActivated() {
        return adapter != null && adapter.isEnabled();
    }

    public void activateBluetooth() {
        activity.startActivity(new Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE));
    }

    public String getRandomUUID() {
        return UUID.randomUUID().toString();
    }

    public String getState() {
        return state;
    }

    public Activity getActivity() {
        return activity;
    }

    public void getPairedDevices(ArrayList<HashMap<String, Object>> results) {
        if (adapter == null) return;
        try {
            for (BluetoothDevice d : adapter.getBondedDevices()) {
                HashMap<String, Object> m = new HashMap<>();
                m.put("name", d.getName());
                m.put("address", d.getAddress());
                results.add(m);
            }
        } catch (SecurityException e) {
            // sem a permissão BLUETOOTH_CONNECT (Android 12+)
        }
    }

    public void readyConnection(BluetoothConnectionListener l, String tag) {
        readyConnection(l, DEFAULT_UUID, tag);
    }

    /** Espera outro aparelho conectar (modo servidor). */
    public void readyConnection(final BluetoothConnectionListener l, final String uuid, final String tag) {
        if (adapter == null) {
            error(l, tag, "Este aparelho não tem Bluetooth");
            return;
        }
        if (!state.equals(STATE_NONE)) return;
        state = STATE_LISTEN;
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    server = adapter.listenUsingRfcommWithServiceRecord("Criador", UUID.fromString(uuid));
                    BluetoothSocket s = server.accept();
                    closeServer();
                    connected(s, l, tag);
                } catch (Exception e) {
                    fail(l, tag, e);
                }
            }
        }).start();
    }

    public void startConnection(BluetoothConnectionListener l, String address, String tag) {
        startConnection(l, DEFAULT_UUID, address, tag);
    }

    /** Conecta no aparelho do endereço (ex.: 00:11:22:33:44:55). */
    public void startConnection(final BluetoothConnectionListener l, final String uuid, final String address, final String tag) {
        if (adapter == null) {
            error(l, tag, "Este aparelho não tem Bluetooth");
            return;
        }
        closeAll();
        state = STATE_CONNECTING;
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    BluetoothDevice d = adapter.getRemoteDevice(address);
                    try {
                        adapter.cancelDiscovery();
                    } catch (SecurityException ignored) {
                    }
                    BluetoothSocket s = d.createRfcommSocketToServiceRecord(UUID.fromString(uuid));
                    s.connect();
                    connected(s, l, tag);
                } catch (Exception e) {
                    fail(l, tag, e);
                }
            }
        }).start();
    }

    public void stopConnection(final BluetoothConnectionListener l, final String tag) {
        state = STATE_NONE;
        closeAll();
        ui.post(new Runnable() {
            @Override
            public void run() {
                if (l != null) l.onConnectionStopped(tag);
            }
        });
    }

    public void sendData(final BluetoothConnectionListener l, final String data, final String tag) {
        if (!state.equals(STATE_CONNECTED) || out == null) {
            error(l, tag, "Bluetooth ainda não está conectado");
            return;
        }
        final byte[] bytes = data.getBytes();
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    out.write(bytes);
                    out.flush();
                    ui.post(new Runnable() {
                        @Override
                        public void run() {
                            if (l != null) l.onDataSent(tag, bytes);
                        }
                    });
                } catch (Exception e) {
                    fail(l, tag, e);
                }
            }
        }).start();
    }

    private void connected(BluetoothSocket s, final BluetoothConnectionListener l, final String tag) throws Exception {
        socket = s;
        out = s.getOutputStream();
        state = STATE_CONNECTED;
        final HashMap<String, Object> dev = new HashMap<>();
        try {
            dev.put("name", s.getRemoteDevice().getName());
        } catch (SecurityException e) {
            dev.put("name", "");
        }
        dev.put("address", s.getRemoteDevice().getAddress());
        ui.post(new Runnable() {
            @Override
            public void run() {
                if (l != null) l.onConnected(tag, dev);
            }
        });
        InputStream in = s.getInputStream();
        byte[] buf = new byte[1024];
        int n;
        while ((n = in.read(buf)) > 0) {
            final byte[] copy = Arrays.copyOf(buf, n);
            final int size = n;
            ui.post(new Runnable() {
                @Override
                public void run() {
                    if (l != null) l.onDataReceived(tag, copy, size);
                }
            });
        }
        throw new java.io.IOException("Conexão encerrada");
    }

    private void fail(BluetoothConnectionListener l, String tag, Exception e) {
        if (state.equals(STATE_NONE)) return; // parada de propósito
        state = STATE_NONE;
        closeAll();
        error(l, tag, e.getMessage() == null ? e.toString() : e.getMessage());
    }

    private void error(final BluetoothConnectionListener l, final String tag, final String msg) {
        final String st = state;
        ui.post(new Runnable() {
            @Override
            public void run() {
                if (l != null) l.onConnectionError(tag, st, msg);
            }
        });
    }

    private static void closeServer() {
        try {
            if (server != null) server.close();
        } catch (Exception ignored) {
        }
        server = null;
    }

    private static void closeAll() {
        closeServer();
        try {
            if (socket != null) socket.close();
        } catch (Exception ignored) {
        }
        socket = null;
        out = null;
    }
}
''';
