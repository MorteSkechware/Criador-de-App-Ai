/// FirebaseLite.java: Firebase (Realtime Database, Auth e Storage) pelo REST, sem biblioteca, com as mesmas classes que o
/// Sketchware usa. Vai junto no app gerado quando uma tela tem componente Firebase.
library;

const firebaseLiteJava = r'''package PKG;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.net.URLConnection;
import java.net.URLEncoder;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Random;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Firebase (Realtime Database e Authentication) pelo REST, sem biblioteca: as mesmas classes e métodos
 * que o Sketchware usa (FirebaseDatabase, DatabaseReference, ChildEventListener, FirebaseAuth...).
 * Escrito do zero pelo Criador de Apps IA. Configure a URL do banco e a chave da web nas configurações do app.
 */
public final class FirebaseLite {
    private FirebaseLite() {}

    static String dbUrl = "";
    static String apiKey = "";
    static String bucket = "";
    static SharedPreferences prefs;
    static final Handler ui = new Handler(Looper.getMainLooper());

    /** Chamado no onCreate de cada tela (com o bucket do Storage). */
    public static void init(Context c, String url, String key, String storageBucket) {
        init(c, url, key);
        String b = storageBucket == null ? "" : storageBucket.trim();
        if (b.startsWith("gs://")) b = b.substring(5);
        while (b.endsWith("/")) b = b.substring(0, b.length() - 1);
        bucket = b;
    }

    /** Bucket do Storage: o configurado ou, sem ele, o padrão do projeto (nome-do-projeto.appspot.com). */
    static String bucket() {
        if (!bucket.isEmpty()) return bucket;
        String h = dbUrl.replaceFirst("^https?://", "");
        int dot = h.indexOf('.');
        String id = dot > 0 ? h.substring(0, dot) : h;
        if (id.endsWith("-default-rtdb")) id = id.substring(0, id.length() - "-default-rtdb".length());
        return id + ".appspot.com";
    }

    /** Chamado no onCreate de cada tela. */
    public static void init(Context c, String url, String key) {
        String u = url == null ? "" : url.trim();
        if (!u.isEmpty() && !u.startsWith("http")) u = "https://" + u;
        while (u.endsWith("/")) u = u.substring(0, u.length() - 1);
        dbUrl = u;
        apiKey = key == null ? "" : key.trim();
        if (prefs == null) prefs = c.getApplicationContext().getSharedPreferences("criador_firebase", Context.MODE_PRIVATE);
    }

    // ------------------------------------------------------------------ HTTP
    static String http(String method, String url, String body, String contentType) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(15000);
        c.setReadTimeout(30000);
        c.setRequestMethod(method);
        if (body != null) {
            c.setDoOutput(true);
            c.setRequestProperty("Content-Type", contentType == null ? "application/json; charset=utf-8" : contentType);
            OutputStream o = c.getOutputStream();
            o.write(body.getBytes("UTF-8"));
            o.close();
        }
        int code = c.getResponseCode();
        InputStream in = code >= 400 ? c.getErrorStream() : c.getInputStream();
        String text = "";
        if (in != null) {
            ByteArrayOutputStream b = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) b.write(buf, 0, n);
            in.close();
            text = b.toString("UTF-8");
        }
        c.disconnect();
        if (code >= 400) throw new Exception(errorOf(text, code));
        return text;
    }

    static String errorOf(String text, int code) {
        try {
            JSONObject j = new JSONObject(text);
            Object e = j.opt("error");
            if (e instanceof JSONObject) return ((JSONObject) e).optString("message", "HTTP " + code);
            if (e != null) return String.valueOf(e);
        } catch (Exception ignored) {
        }
        return "HTTP " + code;
    }

    static void background(Runnable r) {
        new Thread(r).start();
    }

    // ------------------------------------------------------------------ JSON <-> Java
    static Object fromJson(Object v) {
        if (v == null || v == JSONObject.NULL) return null;
        if (v instanceof JSONObject) {
            HashMap<String, Object> m = new HashMap<>();
            JSONObject o = (JSONObject) v;
            Iterator<String> it = o.keys();
            while (it.hasNext()) {
                String k = it.next();
                m.put(k, fromJson(o.opt(k)));
            }
            return m;
        }
        if (v instanceof JSONArray) {
            ArrayList<Object> l = new ArrayList<>();
            JSONArray a = (JSONArray) v;
            for (int i = 0; i < a.length(); i++) l.add(fromJson(a.opt(i)));
            return l;
        }
        if (v instanceof Integer) return Long.valueOf((Integer) v);
        return v;
    }

    static Object toJson(Object v) {
        if (v == null) return JSONObject.NULL;
        if (v instanceof Map) {
            JSONObject o = new JSONObject();
            for (Object e : ((Map<?, ?>) v).entrySet()) {
                Map.Entry<?, ?> x = (Map.Entry<?, ?>) e;
                try {
                    o.put(String.valueOf(x.getKey()), toJson(x.getValue()));
                } catch (Exception ignored) {
                }
            }
            return o;
        }
        if (v instanceof Iterable) {
            JSONArray a = new JSONArray();
            for (Object x : (Iterable<?>) v) a.put(toJson(x));
            return a;
        }
        if (v instanceof Double) {
            double d = (Double) v;
            if (d == Math.rint(d) && !Double.isInfinite(d) && Math.abs(d) < 9.0E15) return (long) d;
        }
        return v;
    }

    static String jsonText(Object v) {
        Object j = toJson(v);
        return j instanceof String ? JSONObject.quote((String) j) : String.valueOf(j);
    }

    static Object parse(String text) throws Exception {
        String t = text == null ? "" : text.trim();
        if (t.isEmpty() || t.equals("null")) return null;
        if (t.startsWith("{")) return fromJson(new JSONObject(t));
        if (t.startsWith("[")) return fromJson(new JSONArray(t));
        return fromJson(new JSONArray("[" + t + "]").opt(0));
    }

    // ------------------------------------------------------------------ Database
    public static class FirebaseDatabase {
        private static final FirebaseDatabase instance = new FirebaseDatabase();

        public static FirebaseDatabase getInstance() {
            return instance;
        }

        public DatabaseReference getReference(String path) {
            return new DatabaseReference(path);
        }

        public DatabaseReference getReference() {
            return new DatabaseReference("");
        }
    }

    public static class DatabaseError {
        private final String message;
        private final int code;

        DatabaseError(String message, int code) {
            this.message = message;
            this.code = code;
        }

        public String getMessage() {
            return message;
        }

        public int getCode() {
            return code;
        }

        public String getDetails() {
            return message;
        }

        public Exception toException() {
            return new Exception(message);
        }
    }

    public static abstract class GenericTypeIndicator<T> {}

    public interface ValueEventListener {
        void onDataChange(DataSnapshot snapshot);

        void onCancelled(DatabaseError error);
    }

    public interface ChildEventListener {
        void onChildAdded(DataSnapshot snapshot, String previousChildName);

        void onChildChanged(DataSnapshot snapshot, String previousChildName);

        void onChildMoved(DataSnapshot snapshot, String previousChildName);

        void onChildRemoved(DataSnapshot snapshot);

        void onCancelled(DatabaseError error);
    }

    public static class DataSnapshot {
        private final String key;
        private final Object value;

        DataSnapshot(String key, Object value) {
            this.key = key;
            this.value = value;
        }

        public String getKey() {
            return key;
        }

        public Object getValue() {
            return value;
        }

        @SuppressWarnings("unchecked")
        public <T> T getValue(GenericTypeIndicator<T> t) {
            return (T) value;
        }

        @SuppressWarnings("unchecked")
        public <T> T getValue(Class<T> c) {
            if (value == null) return null;
            if (c == String.class) return (T) String.valueOf(value);
            if ((c == Double.class || c == double.class) && value instanceof Number) return (T) Double.valueOf(((Number) value).doubleValue());
            if ((c == Long.class || c == long.class) && value instanceof Number) return (T) Long.valueOf(((Number) value).longValue());
            if ((c == Integer.class || c == int.class) && value instanceof Number) return (T) Integer.valueOf(((Number) value).intValue());
            return (T) value;
        }

        public boolean exists() {
            return value != null;
        }

        public boolean hasChildren() {
            return value instanceof Map && !((Map<?, ?>) value).isEmpty();
        }

        public boolean hasChild(String path) {
            return child(path).exists();
        }

        public long getChildrenCount() {
            if (value instanceof Map) return ((Map<?, ?>) value).size();
            if (value instanceof ArrayList) return ((ArrayList<?>) value).size();
            return 0;
        }

        public DataSnapshot child(String path) {
            Object v = value;
            String last = path;
            for (String p : path.split("/")) {
                if (p.isEmpty()) continue;
                last = p;
                if (v instanceof Map) v = ((Map<?, ?>) v).get(p);
                else v = null;
            }
            return new DataSnapshot(last, v);
        }

        public Iterable<DataSnapshot> getChildren() {
            ArrayList<DataSnapshot> l = new ArrayList<>();
            if (value instanceof Map) {
                for (Object e : ((Map<?, ?>) value).entrySet()) {
                    Map.Entry<?, ?> x = (Map.Entry<?, ?>) e;
                    l.add(new DataSnapshot(String.valueOf(x.getKey()), x.getValue()));
                }
            } else if (value instanceof ArrayList) {
                ArrayList<?> a = (ArrayList<?>) value;
                for (int i = 0; i < a.size(); i++) if (a.get(i) != null) l.add(new DataSnapshot(String.valueOf(i), a.get(i)));
            }
            return l;
        }
    }

    public static class DatabaseReference {
        private final String path;
        private final HashMap<Object, Thread> listeners = new HashMap<>();

        DatabaseReference(String path) {
            String p = path == null ? "" : path.trim();
            while (p.startsWith("/")) p = p.substring(1);
            while (p.endsWith("/")) p = p.substring(0, p.length() - 1);
            this.path = p;
        }

        public String getKey() {
            int i = path.lastIndexOf('/');
            return path.isEmpty() ? null : path.substring(i + 1);
        }

        public DatabaseReference child(String p) {
            return new DatabaseReference(path.isEmpty() ? p : path + "/" + p);
        }

        public DatabaseReference getRef() {
            return this;
        }

        public DatabaseReference push() {
            return child(pushId());
        }

        private String url(String extra) throws Exception {
            if (dbUrl.isEmpty()) throw new Exception("Configure a URL do Firebase nas configurações do app");
            StringBuilder u = new StringBuilder(dbUrl).append('/');
            for (String part : path.split("/")) {
                if (part.isEmpty()) continue;
                u.append(URLEncoder.encode(part, "UTF-8").replace("+", "%20")).append('/');
            }
            u.setLength(u.length() - 1);
            u.append(".json");
            String token = FirebaseAuth.getInstance().token();
            String q = extra == null ? "" : extra;
            if (token != null) q = q.isEmpty() ? "auth=" + token : q + "&auth=" + token;
            if (!q.isEmpty()) u.append('?').append(q);
            return u.toString();
        }

        private Task<Void> send(final String method, final String query, final Object value) {
            final Task<Void> t = new Task<>();
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        http(method, url(query), value == null ? null : jsonText(value), null);
                        t.finish(null, null);
                    } catch (Exception e) {
                        t.finish(null, e);
                    }
                }
            });
            return t;
        }

        public Task<Void> setValue(Object v) {
            return v == null ? removeValue() : send("PUT", null, v);
        }

        public Task<Void> updateChildren(Map<String, Object> m) {
            return send("POST", "x-http-method-override=PATCH", m);
        }

        public Task<Void> removeValue() {
            return send("DELETE", null, null);
        }

        private void read(final ValueEventListener l) {
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        final Object v = filter(parse(http("GET", url(null), null, null)));
                        ui.post(new Runnable() {
                            @Override
                            public void run() {
                                l.onDataChange(new DataSnapshot(getKey(), v));
                            }
                        });
                    } catch (final Exception e) {
                        ui.post(new Runnable() {
                            @Override
                            public void run() {
                                l.onCancelled(new DatabaseError(String.valueOf(e.getMessage()), -1));
                            }
                        });
                    }
                }
            });
        }

        public void addListenerForSingleValueEvent(ValueEventListener l) {
            read(l);
        }

        /** Acompanha o caminho (consulta a cada 2 segundos e avisa quando muda). */
        public ValueEventListener addValueEventListener(final ValueEventListener l) {
            watch(l, new Watcher() {
                Object last = new Object();

                @Override
                public void update(Object v) {
                    if (last != null && last.equals(v)) return;
                    if (last == null && v == null) return;
                    last = v;
                    l.onDataChange(new DataSnapshot(getKey(), v));
                }
            });
            return l;
        }

        /** Avisa filho novo, alterado ou removido (consulta a cada 2 segundos). */
        public ChildEventListener addChildEventListener(final ChildEventListener l) {
            watch(l, new Watcher() {
                HashMap<String, Object> last = new HashMap<>();

                @Override
                public void update(Object v) {
                    HashMap<String, Object> now = new HashMap<>();
                    for (DataSnapshot d : new DataSnapshot(getKey(), v).getChildren()) now.put(d.getKey(), d.getValue());
                    for (Map.Entry<String, Object> e : now.entrySet()) {
                        if (!last.containsKey(e.getKey())) l.onChildAdded(new DataSnapshot(e.getKey(), e.getValue()), null);
                        else if (!String.valueOf(last.get(e.getKey())).equals(String.valueOf(e.getValue()))) l.onChildChanged(new DataSnapshot(e.getKey(), e.getValue()), null);
                    }
                    for (Map.Entry<String, Object> e : last.entrySet()) {
                        if (!now.containsKey(e.getKey())) l.onChildRemoved(new DataSnapshot(e.getKey(), e.getValue()));
                    }
                    last = now;
                }
            });
            return l;
        }

        interface Watcher {
            void update(Object v);
        }

        private void watch(final Object key, final Watcher w) {
            removeEventListener(key);
            Thread t = new Thread(new Runnable() {
                @Override
                public void run() {
                    while (!Thread.currentThread().isInterrupted()) {
                        try {
                            final Object v = filter(parse(http("GET", url(null), null, null)));
                            ui.post(new Runnable() {
                                @Override
                                public void run() {
                                    if (listeners.containsKey(key)) w.update(v);
                                }
                            });
                        } catch (final Exception e) {
                            if (Thread.currentThread().isInterrupted()) return;
                            ui.post(new Runnable() {
                                @Override
                                public void run() {
                                    if (key instanceof ChildEventListener) ((ChildEventListener) key).onCancelled(new DatabaseError(String.valueOf(e.getMessage()), -1));
                                    else if (key instanceof ValueEventListener) ((ValueEventListener) key).onCancelled(new DatabaseError(String.valueOf(e.getMessage()), -1));
                                }
                            });
                        }
                        try {
                            Thread.sleep(2000);
                        } catch (InterruptedException e) {
                            return;
                        }
                    }
                }
            });
            listeners.put(key, t);
            t.start();
        }

        public void removeEventListener(Object l) {
            Thread t = listeners.remove(l);
            if (t != null) t.interrupt();
        }

        // ---------------------------------------------- consultas (orderByChild, equalTo, limitTo…)
        // O REST devolve o caminho inteiro e o filtro/ordem é feito aqui, na mesma ordem do Firebase.
        String order; // null = sem ordem; "$key"; "$value"; ou o caminho do filho
        Object eq, start, end;
        boolean hasEq, hasStart, hasEnd;
        int first = -1, last = -1;

        private Query copy() {
            Query q = new Query(path);
            q.order = order;
            q.eq = eq;
            q.start = start;
            q.end = end;
            q.hasEq = hasEq;
            q.hasStart = hasStart;
            q.hasEnd = hasEnd;
            q.first = first;
            q.last = last;
            return q;
        }

        public Query orderByChild(String c) {
            Query q = copy();
            q.order = c;
            return q;
        }

        public Query orderByKey() {
            return orderByChild("$key");
        }

        public Query orderByValue() {
            return orderByChild("$value");
        }

        private Query eq(Object v) {
            Query q = copy();
            q.eq = v;
            q.hasEq = true;
            return q;
        }

        public Query equalTo(String v) { return eq(v); }
        public Query equalTo(double v) { return eq(v); }
        public Query equalTo(boolean v) { return eq(v); }

        private Query from(Object v) {
            Query q = copy();
            q.start = v;
            q.hasStart = true;
            return q;
        }

        public Query startAt(String v) { return from(v); }
        public Query startAt(double v) { return from(v); }

        private Query to(Object v) {
            Query q = copy();
            q.end = v;
            q.hasEnd = true;
            return q;
        }

        public Query endAt(String v) { return to(v); }
        public Query endAt(double v) { return to(v); }

        public Query limitToFirst(int n) {
            Query q = copy();
            q.first = n;
            return q;
        }

        public Query limitToLast(int n) {
            Query q = copy();
            q.last = n;
            return q;
        }

        Object filter(Object v) {
            if (order == null && !hasEq && !hasStart && !hasEnd && first < 0 && last < 0) return v;
            if (!(v instanceof Map)) return v;
            final String o = order;
            ArrayList<Map.Entry<?, ?>> keep = new ArrayList<>();
            for (Map.Entry<?, ?> e : ((Map<?, ?>) v).entrySet()) {
                Object k = sortValue(o, e);
                if (hasEq && compare(k, eq) != 0) continue;
                if (hasStart && compare(k, start) < 0) continue;
                if (hasEnd && compare(k, end) > 0) continue;
                keep.add(e);
            }
            Collections.sort(keep, new Comparator<Map.Entry<?, ?>>() {
                @Override
                public int compare(Map.Entry<?, ?> a, Map.Entry<?, ?> b) {
                    int c = o == null || "$key".equals(o) ? 0 : DatabaseReference.compare(sortValue(o, a), sortValue(o, b));
                    return c != 0 ? c : String.valueOf(a.getKey()).compareTo(String.valueOf(b.getKey()));
                }
            });
            if (first >= 0 && keep.size() > first) keep = new ArrayList<>(keep.subList(0, first));
            if (last >= 0 && keep.size() > last) keep = new ArrayList<>(keep.subList(keep.size() - last, keep.size()));
            LinkedHashMap<Object, Object> out = new LinkedHashMap<>();
            for (Map.Entry<?, ?> e : keep) out.put(e.getKey(), e.getValue());
            return out;
        }

        static Object sortValue(String o, Map.Entry<?, ?> e) {
            if ("$key".equals(o)) return String.valueOf(e.getKey());
            Object v = e.getValue();
            if (o == null || "$value".equals(o)) return v;
            for (String part : o.split("/")) {
                if (!(v instanceof Map)) return null;
                v = ((Map<?, ?>) v).get(part);
            }
            return v;
        }

        // ordem do Firebase: null < false < true < números < textos < objetos
        private static int rank(Object o) {
            if (o == null) return 0;
            if (o instanceof Boolean) return ((Boolean) o) ? 2 : 1;
            if (o instanceof Number) return 3;
            if (o instanceof String) return 4;
            return 5;
        }

        static int compare(Object a, Object b) {
            int ra = rank(a), rb = rank(b);
            if (ra != rb) return ra < rb ? -1 : 1;
            if (ra == 3) return Double.compare(((Number) a).doubleValue(), ((Number) b).doubleValue());
            if (ra == 4) return ((String) a).compareTo((String) b);
            return 0;
        }
    }

    /** Consulta do Firebase (orderByChild(...).equalTo(...)…): um caminho com filtro. */
    public static class Query extends DatabaseReference {
        Query(String path) {
            super(path);
        }
    }

    /** Chave de push no formato do Firebase (ordenada pelo tempo). */
    private static long lastPush = 0;
    private static final int[] lastRand = new int[12];
    private static final String PUSH_CHARS = "-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz";
    private static final Random random = new Random();

    static synchronized String pushId() {
        long now = System.currentTimeMillis();
        boolean same = now == lastPush;
        lastPush = now;
        char[] ts = new char[8];
        for (int i = 7; i >= 0; i--) {
            ts[i] = PUSH_CHARS.charAt((int) (now % 64));
            now /= 64;
        }
        StringBuilder id = new StringBuilder(new String(ts));
        if (!same) {
            for (int i = 0; i < 12; i++) lastRand[i] = random.nextInt(64);
        } else {
            int i = 11;
            while (i >= 0 && lastRand[i] == 63) {
                lastRand[i] = 0;
                i--;
            }
            if (i >= 0) lastRand[i]++;
        }
        for (int i = 0; i < 12; i++) id.append(PUSH_CHARS.charAt(lastRand[i]));
        return id.toString();
    }

    // ------------------------------------------------------------------ Tarefas (resultado assíncrono)
    public interface OnCompleteListener<T> {
        void onComplete(Task<T> task);
    }

    public interface OnSuccessListener<T> {
        void onSuccess(T result);
    }

    public interface OnFailureListener {
        void onFailure(Exception e);
    }

    public static class Task<T> {
        private boolean done, ok;
        private T result;
        private Exception error;
        private final ArrayList<OnCompleteListener<T>> listeners = new ArrayList<>();

        void finish(final T r, final Exception e) {
            ui.post(new Runnable() {
                @Override
                public void run() {
                    done = true;
                    ok = e == null;
                    result = r;
                    error = e;
                    for (OnCompleteListener<T> l : listeners) l.onComplete(Task.this);
                    listeners.clear();
                }
            });
        }

        public Task<T> addOnCompleteListener(OnCompleteListener<T> l) {
            if (l == null) return this;
            if (done) l.onComplete(this);
            else listeners.add(l);
            return this;
        }

        public Task<T> addOnCompleteListener(android.app.Activity a, OnCompleteListener<T> l) {
            return addOnCompleteListener(l);
        }

        public Task<T> addOnSuccessListener(final OnSuccessListener<T> l) {
            return addOnCompleteListener(new OnCompleteListener<T>() {
                @Override
                public void onComplete(Task<T> t) {
                    if (t.isSuccessful()) l.onSuccess(t.getResult());
                }
            });
        }

        public Task<T> addOnFailureListener(final OnFailureListener l) {
            return addOnCompleteListener(new OnCompleteListener<T>() {
                @Override
                public void onComplete(Task<T> t) {
                    if (!t.isSuccessful()) l.onFailure(t.getException());
                }
            });
        }

        public boolean isComplete() {
            return done;
        }

        public boolean isSuccessful() {
            return done && ok;
        }

        public T getResult() {
            return result;
        }

        public Exception getException() {
            return error;
        }
    }

    // ------------------------------------------------------------------ Authentication
    public static class FirebaseUser {
        private final String uid, email, name, photo;
        private final boolean anonymous, verified;

        FirebaseUser(String uid, String email, boolean anonymous, String name, String photo, boolean verified) {
            this.uid = uid;
            this.email = email;
            this.anonymous = anonymous;
            this.name = name;
            this.photo = photo;
            this.verified = verified;
        }

        public String getUid() {
            return uid;
        }

        public String getEmail() {
            return email;
        }

        public boolean isAnonymous() {
            return anonymous;
        }

        public String getDisplayName() {
            return name;
        }

        public String getPhotoUrl() {
            return photo;
        }

        public boolean isEmailVerified() {
            return verified;
        }

        public Task<Void> sendEmailVerification() {
            return FirebaseAuth.getInstance().sendEmailVerification();
        }

        public Task<Void> updateEmail(String email) {
            return FirebaseAuth.getInstance().updateEmail(email);
        }

        public Task<Void> updatePassword(String password) {
            return FirebaseAuth.getInstance().updatePassword(password);
        }

        public Task<Void> delete() {
            return FirebaseAuth.getInstance().deleteUser();
        }

        public Task<Void> reload() {
            return FirebaseAuth.getInstance().reloadUser();
        }
    }

    public static class AuthResult {
        private final FirebaseUser user;

        AuthResult(FirebaseUser user) {
            this.user = user;
        }

        public FirebaseUser getUser() {
            return user;
        }
    }

    public static class FirebaseAuth {
        private static final FirebaseAuth instance = new FirebaseAuth();

        public static FirebaseAuth getInstance() {
            return instance;
        }

        private String get(String k) {
            return prefs == null ? "" : prefs.getString(k, "");
        }

        public FirebaseUser getCurrentUser() {
            String uid = get("uid");
            return uid.isEmpty() ? null : new FirebaseUser(uid, get("email"), "1".equals(get("anon")), get("name"), get("photo"), "1".equals(get("verified")));
        }

        /** Token para o banco (renova sozinho quando vence). Rodar fora da tela principal. */
        String token() {
            if (prefs == null || get("refresh").isEmpty()) return null;
            long exp = prefs.getLong("exp", 0);
            if (System.currentTimeMillis() < exp - 60000) return get("token");
            try {
                String r = http("POST", "https://securetoken.googleapis.com/v1/token?key=" + apiKey,
                        "grant_type=refresh_token&refresh_token=" + URLEncoder.encode(get("refresh"), "UTF-8"), "application/x-www-form-urlencoded");
                JSONObject j = new JSONObject(r);
                prefs.edit()
                        .putString("token", j.optString("id_token"))
                        .putString("refresh", j.optString("refresh_token", get("refresh")))
                        .putLong("exp", System.currentTimeMillis() + 1000L * j.optLong("expires_in", 3600))
                        .apply();
                return j.optString("id_token");
            } catch (Exception e) {
                return get("token");
            }
        }

        private Task<AuthResult> account(final String action, final JSONObject body, final boolean anon) {
            final Task<AuthResult> t = new Task<>();
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        if (apiKey.isEmpty()) throw new Exception("Configure a chave da web (API key) do Firebase nas configurações do app");
                        body.put("returnSecureToken", true);
                        JSONObject j = new JSONObject(http("POST", "https://identitytoolkit.googleapis.com/v1/accounts:" + action + "?key=" + apiKey, body.toString(), null));
                        prefs.edit()
                                .putString("uid", j.optString("localId"))
                                .putString("email", j.optString("email"))
                                .putString("anon", anon ? "1" : "0")
                                .putString("name", j.optString("displayName"))
                                .putString("photo", j.optString("profilePicture", j.optString("photoUrl")))
                                .putString("verified", "0")
                                .putString("token", j.optString("idToken"))
                                .putString("refresh", j.optString("refreshToken"))
                                .putLong("exp", System.currentTimeMillis() + 1000L * j.optLong("expiresIn", 3600))
                                .apply();
                        t.finish(new AuthResult(getCurrentUser()), null);
                    } catch (Exception e) {
                        t.finish(null, e);
                    }
                }
            });
            return t;
        }

        private static JSONObject login(String email, String password) {
            JSONObject o = new JSONObject();
            try {
                o.put("email", email);
                o.put("password", password);
            } catch (Exception ignored) {
            }
            return o;
        }

        public Task<AuthResult> createUserWithEmailAndPassword(String email, String password) {
            return account("signUp", login(email, password), false);
        }

        public Task<AuthResult> signInWithEmailAndPassword(String email, String password) {
            return account("signInWithPassword", login(email, password), false);
        }

        public Task<AuthResult> signInAnonymously() {
            return account("signUp", new JSONObject(), true);
        }

        public Task<Void> sendPasswordResetEmail(final String email) {
            final Task<Void> t = new Task<>();
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        JSONObject o = new JSONObject();
                        o.put("requestType", "PASSWORD_RESET");
                        o.put("email", email);
                        http("POST", "https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=" + apiKey, o.toString(), null);
                        t.finish(null, null);
                    } catch (Exception e) {
                        t.finish(null, e);
                    }
                }
            });
            return t;
        }

        /** Pedido para a conta que entrou (precisa de idToken). save = guardar o que voltou (e-mail, nome, tokens novos). */
        private Task<Void> userCall(final String action, final JSONObject body, final boolean save) {
            final Task<Void> t = new Task<>();
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        if (apiKey.isEmpty()) throw new Exception("Configure a chave da web (API key) do Firebase nas configurações do app");
                        String tk = token();
                        if (tk == null || tk.isEmpty()) throw new Exception("Entre na conta primeiro");
                        body.put("idToken", tk);
                        if (save) body.put("returnSecureToken", true);
                        JSONObject j = new JSONObject(http("POST", "https://identitytoolkit.googleapis.com/v1/accounts:" + action + "?key=" + apiKey, body.toString(), null));
                        if ("delete".equals(action)) {
                            signOut();
                        } else if ("lookup".equals(action)) {
                            JSONArray us = j.optJSONArray("users");
                            JSONObject u = us != null && us.length() > 0 ? us.getJSONObject(0) : new JSONObject();
                            prefs.edit()
                                    .putString("email", u.optString("email", get("email")))
                                    .putString("name", u.optString("displayName"))
                                    .putString("photo", u.optString("photoUrl"))
                                    .putString("verified", u.optBoolean("emailVerified") ? "1" : "0")
                                    .apply();
                        } else if (save) {
                            SharedPreferences.Editor e = prefs.edit();
                            if (j.has("email")) e.putString("email", j.optString("email"));
                            if (j.has("displayName")) e.putString("name", j.optString("displayName"));
                            if (j.has("photoUrl")) e.putString("photo", j.optString("photoUrl"));
                            if (j.has("emailVerified")) e.putString("verified", j.optBoolean("emailVerified") ? "1" : "0");
                            if (!j.optString("idToken").isEmpty()) {
                                e.putString("token", j.optString("idToken"))
                                        .putString("refresh", j.optString("refreshToken", get("refresh")))
                                        .putLong("exp", System.currentTimeMillis() + 1000L * j.optLong("expiresIn", 3600));
                            }
                            e.apply();
                        }
                        t.finish(null, null);
                    } catch (Exception e) {
                        t.finish(null, e);
                    }
                }
            });
            return t;
        }

        public Task<Void> sendEmailVerification() {
            JSONObject o = new JSONObject();
            try {
                o.put("requestType", "VERIFY_EMAIL");
            } catch (Exception ignored) {
            }
            return userCall("sendOobCode", o, false);
        }

        public Task<Void> updateEmail(String email) {
            JSONObject o = new JSONObject();
            try {
                o.put("email", email);
            } catch (Exception ignored) {
            }
            return userCall("update", o, true);
        }

        public Task<Void> updatePassword(String password) {
            JSONObject o = new JSONObject();
            try {
                o.put("password", password);
            } catch (Exception ignored) {
            }
            return userCall("update", o, true);
        }

        /** Muda o nome e a foto (url) do usuário; texto vazio = não mudar. */
        public Task<Void> updateProfile(String name, String photoUrl) {
            JSONObject o = new JSONObject();
            try {
                if (name != null && !name.isEmpty()) o.put("displayName", name);
                if (photoUrl != null && !photoUrl.isEmpty()) o.put("photoUrl", photoUrl);
            } catch (Exception ignored) {
            }
            return userCall("update", o, true);
        }

        public Task<Void> deleteUser() {
            return userCall("delete", new JSONObject(), false);
        }

        /** Busca de novo os dados da conta (e-mail verificado, nome, foto). */
        public Task<Void> reloadUser() {
            return userCall("lookup", new JSONObject(), false);
        }

        public void signOut() {
            if (prefs != null) prefs.edit().clear().apply();
        }
    }

    // ------------------------------------------------------------------ Storage (arquivos)
    public static class FirebaseStorage {
        private static final FirebaseStorage instance = new FirebaseStorage();

        public static FirebaseStorage getInstance() {
            return instance;
        }

        public StorageReference getReference(String path) {
            return new StorageReference(path);
        }
    }

    /** Pasta do Firebase Storage: enviar, baixar e apagar arquivos, com os eventos do Sketchware. */
    public static class StorageReference {
        public interface Listener {
            void onUploadProgress(double progressValue);

            void onDownloadProgress(double progressValue);

            void onUploadSuccess(String downloadUrl);

            void onDownloadSuccess(double totalByteCount);

            void onDeleteSuccess();

            void onFailure(String message);
        }

        private final String folder;
        private Listener listener;

        public StorageReference(String path) {
            String f = path == null ? "" : path.trim();
            while (f.startsWith("/")) f = f.substring(1);
            while (f.endsWith("/")) f = f.substring(0, f.length() - 1);
            folder = f;
        }

        public void setListener(Listener l) {
            listener = l;
        }

        private static String enc(String s) throws Exception {
            return URLEncoder.encode(s, "UTF-8").replace("+", "%20");
        }

        private static String base() {
            return "https://firebasestorage.googleapis.com/v0/b/" + bucket() + "/o";
        }

        private static HttpURLConnection open(String url, String method) throws Exception {
            HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
            c.setRequestMethod(method);
            c.setConnectTimeout(20000);
            c.setReadTimeout(60000);
            String tk = FirebaseAuth.getInstance().token();
            if (tk != null && !tk.isEmpty() && url.startsWith("https://firebasestorage.googleapis.com/")) {
                c.setRequestProperty("Authorization", "Firebase " + tk);
            }
            return c;
        }

        private static String read(HttpURLConnection c) throws Exception {
            int code = c.getResponseCode();
            InputStream in = code >= 400 ? c.getErrorStream() : c.getInputStream();
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (in != null) {
                byte[] buf = new byte[8192];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                in.close();
            }
            String text = out.toString("UTF-8");
            if (code >= 400) throw new Exception(errorOf(text, code));
            return text;
        }

        private void fail(final Exception e) {
            ui.post(new Runnable() {
                @Override
                public void run() {
                    if (listener != null) listener.onFailure(e.getMessage() == null ? e.toString() : e.getMessage());
                }
            });
        }

        private void progress(final boolean up, final double p) {
            ui.post(new Runnable() {
                @Override
                public void run() {
                    if (listener == null) return;
                    if (up) listener.onUploadProgress(p);
                    else listener.onDownloadProgress(p);
                }
            });
        }

        /** Nome do arquivo no Storage a partir da url de download (ou do caminho dentro da pasta). */
        private String objectOf(String url) throws Exception {
            String u = url == null ? "" : url.trim();
            int o = u.indexOf("/o/");
            if (o >= 0) {
                String n = u.substring(o + 3);
                int q = n.indexOf('?');
                if (q >= 0) n = n.substring(0, q);
                return java.net.URLDecoder.decode(n, "UTF-8");
            }
            if (u.startsWith("gs://")) {
                u = u.substring(5);
                int sl = u.indexOf('/');
                return sl >= 0 ? u.substring(sl + 1) : "";
            }
            return folder.isEmpty() ? u : folder + "/" + u;
        }

        /** Envia o arquivo do aparelho [path] com o nome [name] para esta pasta. */
        public void upload(final String path, final String name) {
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        File f = new File(path);
                        if (!f.isFile()) throw new Exception("Arquivo não encontrado: " + path);
                        String obj = folder.isEmpty() ? name : folder + "/" + name;
                        HttpURLConnection c = open(base() + "?uploadType=media&name=" + enc(obj), "POST");
                        String type = URLConnection.guessContentTypeFromName(name);
                        c.setRequestProperty("Content-Type", type == null ? "application/octet-stream" : type);
                        c.setDoOutput(true);
                        long total = f.length();
                        c.setFixedLengthStreamingMode(total);
                        OutputStream out = c.getOutputStream();
                        InputStream in = new FileInputStream(f);
                        byte[] buf = new byte[16384];
                        long sent = 0;
                        int n, last = -1;
                        while ((n = in.read(buf)) > 0) {
                            out.write(buf, 0, n);
                            sent += n;
                            int pc = total == 0 ? 100 : (int) (sent * 100 / total);
                            if (pc != last) {
                                last = pc;
                                progress(true, pc);
                            }
                        }
                        in.close();
                        out.close();
                        JSONObject j = new JSONObject(read(c));
                        String tokens = j.optString("downloadTokens");
                        int comma = tokens.indexOf(',');
                        if (comma >= 0) tokens = tokens.substring(0, comma);
                        final String link = base() + "/" + enc(j.optString("name", obj)) + "?alt=media" + (tokens.isEmpty() ? "" : "&token=" + tokens);
                        ui.post(new Runnable() {
                            @Override
                            public void run() {
                                if (listener != null) listener.onUploadSuccess(link);
                            }
                        });
                    } catch (Exception e) {
                        fail(e);
                    }
                }
            });
        }

        /** Baixa o arquivo da [url] para o caminho [path] do aparelho. */
        public void download(final String url, final String path) {
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        String u = url == null ? "" : url.trim();
                        if (!u.startsWith("http")) u = base() + "/" + enc(objectOf(u)) + "?alt=media";
                        HttpURLConnection c = open(u, "GET");
                        int code = c.getResponseCode();
                        if (code >= 400) read(c);
                        long total = c.getContentLength();
                        File f = new File(path);
                        if (f.getParentFile() != null) f.getParentFile().mkdirs();
                        InputStream in = c.getInputStream();
                        OutputStream out = new FileOutputStream(f);
                        byte[] buf = new byte[16384];
                        long got = 0;
                        int n, last = -1;
                        while ((n = in.read(buf)) > 0) {
                            out.write(buf, 0, n);
                            got += n;
                            int pc = total <= 0 ? -1 : (int) (got * 100 / total);
                            if (pc >= 0 && pc != last) {
                                last = pc;
                                progress(false, pc);
                            }
                        }
                        in.close();
                        out.close();
                        final double size = got;
                        ui.post(new Runnable() {
                            @Override
                            public void run() {
                                if (listener != null) listener.onDownloadSuccess(size);
                            }
                        });
                    } catch (Exception e) {
                        fail(e);
                    }
                }
            });
        }

        /** Apaga o arquivo da [url] (ou o nome dentro desta pasta). */
        public void delete(final String url) {
            background(new Runnable() {
                @Override
                public void run() {
                    try {
                        read(open(base() + "/" + enc(objectOf(url)), "DELETE"));
                        ui.post(new Runnable() {
                            @Override
                            public void run() {
                                if (listener != null) listener.onDeleteSuccess();
                            }
                        });
                    } catch (Exception e) {
                        fail(e);
                    }
                }
            });
        }
    }
}
''';
