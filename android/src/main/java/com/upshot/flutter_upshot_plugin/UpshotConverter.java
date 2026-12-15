package com.upshot.flutter_upshot_plugin;

import android.os.Bundle;

import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.Serializable;
import java.util.ArrayList;
import java.util.Collection;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;

/**
 * Converts between platform-channel values (Map / List / String / Number / Boolean / null)
 * and what the Upshot SDK takes or returns (Bundle, HashMap, JSONObject, JSONArray).
 */
final class UpshotConverter {

    private UpshotConverter() {
    }

    /** Recursively converts an SDK value into values the platform channel can send. */
    @Nullable
    static Object toFlutter(@Nullable Object value) {
        if (value == null || value == JSONObject.NULL) {
            return null;
        }
        if (value instanceof String || value instanceof Boolean || value instanceof Integer
                || value instanceof Long || value instanceof Double) {
            return value;
        }
        if (value instanceof Number) {
            Number number = (Number) value;
            return number instanceof Float ? (Object) number.doubleValue() : (Object) number.longValue();
        }
        if (value instanceof JSONObject) {
            JSONObject json = (JSONObject) value;
            Map<String, Object> map = new HashMap<>();
            Iterator<String> keys = json.keys();
            while (keys.hasNext()) {
                String key = keys.next();
                map.put(key, toFlutter(json.opt(key)));
            }
            return map;
        }
        if (value instanceof JSONArray) {
            JSONArray json = (JSONArray) value;
            List<Object> list = new ArrayList<>(json.length());
            for (int i = 0; i < json.length(); i++) {
                list.add(toFlutter(json.opt(i)));
            }
            return list;
        }
        if (value instanceof Map) {
            Map<String, Object> map = new HashMap<>();
            for (Map.Entry<?, ?> entry : ((Map<?, ?>) value).entrySet()) {
                map.put(String.valueOf(entry.getKey()), toFlutter(entry.getValue()));
            }
            return map;
        }
        if (value instanceof Collection) {
            List<Object> list = new ArrayList<>();
            for (Object item : (Collection<?>) value) {
                list.add(toFlutter(item));
            }
            return list;
        }
        if (value instanceof Object[]) {
            List<Object> list = new ArrayList<>();
            for (Object item : (Object[]) value) {
                list.add(toFlutter(item));
            }
            return list;
        }
        if (value instanceof Bundle) {
            Bundle bundle = (Bundle) value;
            Map<String, Object> map = new HashMap<>();
            for (String key : bundle.keySet()) {
                map.put(key, toFlutter(bundle.get(key)));
            }
            return map;
        }
        return String.valueOf(value);
    }

    /** {@link #toFlutter} for values that should be a map; anything else becomes an empty map. */
    static Map<String, Object> toFlutterMap(@Nullable Object value) {
        Object converted = toFlutter(value instanceof String ? parseJson((String) value) : value);
        if (converted instanceof Map) {
            //noinspection unchecked
            return (Map<String, Object>) converted;
        }
        return new HashMap<>();
    }

    /** {@link #toFlutter} for values that should be a list; anything else becomes an empty list. */
    static List<Object> toFlutterList(@Nullable Object value) {
        Object converted = toFlutter(value instanceof String ? parseJson((String) value) : value);
        if (converted instanceof List) {
            //noinspection unchecked
            return (List<Object>) converted;
        }
        return new ArrayList<>();
    }

    /** Parses a JSON object or array; returns the string itself if it is not JSON. */
    @Nullable
    static Object parseJson(@Nullable String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        try {
            if (trimmed.startsWith("{")) {
                return new JSONObject(trimmed);
            }
            if (trimmed.startsWith("[")) {
                return new JSONArray(trimmed);
            }
        } catch (Exception ignored) {
            // Not JSON; returned as-is below.
        }
        return value;
    }

    /** A channel map as the HashMap the SDK takes; nested maps and lists are kept. */
    static HashMap<String, Object> toHashMap(@Nullable Map<?, ?> map) {
        HashMap<String, Object> result = new HashMap<>();
        if (map == null) {
            return result;
        }
        for (Map.Entry<?, ?> entry : map.entrySet()) {
            if (entry.getValue() != null) {
                result.put(String.valueOf(entry.getKey()), toSerializable(entry.getValue()));
            }
        }
        return result;
    }

    static HashMap<String, String> toStringHashMap(@Nullable Map<?, ?> map) {
        HashMap<String, String> result = new HashMap<>();
        if (map == null) {
            return result;
        }
        for (Map.Entry<?, ?> entry : map.entrySet()) {
            if (entry.getValue() != null) {
                result.put(String.valueOf(entry.getKey()), String.valueOf(entry.getValue()));
            }
        }
        return result;
    }

    /** A channel map as a Bundle (strings, numbers, booleans; nested values as JSON strings). */
    static Bundle toBundle(@Nullable Map<?, ?> map) {
        Bundle bundle = new Bundle();
        if (map == null) {
            return bundle;
        }
        for (Map.Entry<?, ?> entry : map.entrySet()) {
            String key = String.valueOf(entry.getKey());
            Object value = entry.getValue();
            if (value == null) {
                continue;
            }
            if (value instanceof String) {
                bundle.putString(key, (String) value);
            } else if (value instanceof Boolean) {
                bundle.putBoolean(key, (Boolean) value);
            } else if (value instanceof Integer) {
                bundle.putInt(key, (Integer) value);
            } else if (value instanceof Long) {
                bundle.putLong(key, (Long) value);
            } else if (value instanceof Double) {
                bundle.putDouble(key, (Double) value);
            } else if (value instanceof Map || value instanceof List) {
                bundle.putString(key, String.valueOf(JSONObject.wrap(value)));
            } else {
                bundle.putString(key, String.valueOf(value));
            }
        }
        return bundle;
    }

    /** JSON string of a Bundle's extras (used for push payloads). */
    static String bundleToJsonString(Bundle bundle) {
        JSONObject json = new JSONObject();
        for (String key : bundle.keySet()) {
            try {
                json.put(key, JSONObject.wrap(bundle.get(key)));
            } catch (Exception e) {
                FlutterUpshotPlugin.logException(e);
            }
        }
        return json.toString();
    }

    private static Object toSerializable(Object value) {
        if (value instanceof Map) {
            return toHashMap((Map<?, ?>) value);
        }
        if (value instanceof List) {
            ArrayList<Object> list = new ArrayList<>();
            for (Object item : (List<?>) value) {
                if (item != null) {
                    list.add(toSerializable(item));
                }
            }
            return list;
        }
        return value instanceof Serializable ? value : String.valueOf(value);
    }
}
