// Gson simplificado (sem biblioteca extra): os projetos do Sketchware e a IA usam
// new Gson().toJson(...) e new Gson().fromJson(json, new TypeToken<...>(){}.getType()).
// Vai junto no app gerado só quando o código cita Gson ou TypeToken.

/// Usa Gson/TypeToken (sem estar escrito por extenso em outro pacote).
bool usesGson(String java) => RegExp(r'\b(Gson|TypeToken)\b').hasMatch(java);

/// Imports que a Activity precisa quando usa o Gson.
const gsonImports = 'import com.google.gson.Gson;\nimport com.google.gson.reflect.TypeToken;\n';

const gsonLiteFiles = <String, String>{
  'src/com/google/gson/Gson.java': r'''package com.google.gson;

import java.lang.reflect.ParameterizedType;
import java.lang.reflect.Type;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONObject;
import org.json.JSONTokener;

/**
 * Gson simplificado do Criador de Apps IA (sem biblioteca extra), com o mesmo nome do Gson do Google.
 * Converte listas, mapas, textos, números e booleanos de/para JSON, como os blocos do Sketchware usam.
 */
public class Gson {
    public String toJson(Object o) {
        Object v = wrap(o);
        return v == null ? "null" : (v instanceof String ? JSONObject.quote((String) v) : v.toString());
    }

    @SuppressWarnings("unchecked")
    public <T> T fromJson(String json, Type type) {
        if (json == null) return null;
        try {
            Object v = new JSONTokener(json.trim()).nextValue();
            return (T) convert(v, type);
        } catch (Exception e) {
            throw new JsonSyntaxException(e.getMessage());
        }
    }

    public <T> T fromJson(String json, Class<T> c) {
        return fromJson(json, (Type) c);
    }

    private static Object wrap(Object o) {
        if (o == null || o == JSONObject.NULL) return null;
        if (o instanceof Map) {
            JSONObject j = new JSONObject();
            for (Object e : ((Map<?, ?>) o).entrySet()) {
                Map.Entry<?, ?> en = (Map.Entry<?, ?>) e;
                try {
                    Object w = wrap(en.getValue());
                    j.put(String.valueOf(en.getKey()), w == null ? JSONObject.NULL : w);
                } catch (Exception ignored) {
                }
            }
            return j;
        }
        if (o instanceof Collection) {
            JSONArray a = new JSONArray();
            for (Object x : (Collection<?>) o) {
                Object w = wrap(x);
                a.put(w == null ? JSONObject.NULL : w);
            }
            return a;
        }
        if (o.getClass().isArray()) {
            JSONArray a = new JSONArray();
            int n = java.lang.reflect.Array.getLength(o);
            for (int i = 0; i < n; i++) {
                Object w = wrap(java.lang.reflect.Array.get(o, i));
                a.put(w == null ? JSONObject.NULL : w);
            }
            return a;
        }
        if (o instanceof Number || o instanceof Boolean || o instanceof String) return o;
        if (o instanceof Character) return String.valueOf(o);
        return String.valueOf(o);
    }

    private static Object convert(Object v, Type type) {
        if (v == null || v == JSONObject.NULL) return null;
        Class<?> raw = type instanceof ParameterizedType ? (Class<?>) ((ParameterizedType) type).getRawType()
                : (type instanceof Class ? (Class<?>) type : Object.class);
        Type[] args = type instanceof ParameterizedType ? ((ParameterizedType) type).getActualTypeArguments() : new Type[0];
        if (v instanceof JSONObject && (raw == Object.class || Map.class.isAssignableFrom(raw))) {
            Type vt = args.length == 2 ? args[1] : Object.class;
            HashMap<String, Object> m = new HashMap<>();
            JSONObject j = (JSONObject) v;
            Iterator<String> it = j.keys();
            while (it.hasNext()) {
                String k = it.next();
                m.put(k, convert(j.opt(k), vt));
            }
            return m;
        }
        if (v instanceof JSONArray && (raw == Object.class || Collection.class.isAssignableFrom(raw))) {
            Type et = args.length == 1 ? args[0] : Object.class;
            ArrayList<Object> l = new ArrayList<>();
            JSONArray a = (JSONArray) v;
            for (int i = 0; i < a.length(); i++) l.add(convert(a.opt(i), et));
            return l;
        }
        if (raw == String.class) return String.valueOf(v);
        if (v instanceof Number) {
            Number n = (Number) v;
            if (raw == Integer.class || raw == int.class) return n.intValue();
            if (raw == Long.class || raw == long.class) return n.longValue();
            if (raw == Float.class || raw == float.class) return n.floatValue();
            return n.doubleValue(); // como o Gson: número sem tipo vira Double
        }
        if (raw == Double.class || raw == double.class) return Double.parseDouble(String.valueOf(v));
        if (raw == Integer.class || raw == int.class) return (int) Double.parseDouble(String.valueOf(v));
        if (raw == Boolean.class || raw == boolean.class) return Boolean.parseBoolean(String.valueOf(v));
        return v;
    }

    public static class JsonSyntaxException extends RuntimeException {
        public JsonSyntaxException(String m) {
            super(m);
        }
    }
}
''',
  'src/com/google/gson/reflect/TypeToken.java': r'''package com.google.gson.reflect;

import java.lang.reflect.ParameterizedType;
import java.lang.reflect.Type;

/** Igual ao TypeToken do Gson: new TypeToken<ArrayList<String>>(){}.getType(). */
public class TypeToken<T> {
    private final Type type;

    protected TypeToken() {
        Type s = getClass().getGenericSuperclass();
        type = s instanceof ParameterizedType ? ((ParameterizedType) s).getActualTypeArguments()[0] : Object.class;
    }

    public Type getType() {
        return type;
    }
}
''',
};
