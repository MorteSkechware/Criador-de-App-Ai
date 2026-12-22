/// PatternLockView do Sketchware Pro reescrito pelo Criador: pontos em grade (3x3 por padrão), desenha com o dedo,
/// e devolve o desenho como texto ("0125" = pontos na ordem, a partir de 0).
/// Os nomes dos métodos são os que os blocos e o código do Sketchware Pro usam.
const patternLockJava = r"""
package criador.widget;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.View;
import java.util.ArrayList;
import java.util.List;

public class PatternLockView extends View {
    public interface OnPatternListener {
        void onComplete(String pattern);
    }

    /** Modo do desenho: certo, automático (mostra o desenho inteiro) ou errado. */
    public static class PatternViewMode {
        public static final int CORRECT = 0;
        public static final int AUTO_DRAW = 1;
        public static final int WRONG = 2;
    }

    /** Um ponto do desenho. */
    public static class Dot {
        private final int row, column, id;

        Dot(int id, int count) {
            this.id = id;
            row = id / count;
            column = id % count;
        }

        public int getId() { return id; }
        public int getRow() { return row; }
        public int getColumn() { return column; }
        @Override public boolean equals(Object o) { return o instanceof Dot && ((Dot) o).id == id; }
        @Override public int hashCode() { return id; }
        @Override public String toString() { return String.valueOf(id); }
    }

    private final Paint dot = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final ArrayList<Integer> sel = new ArrayList<>();
    private final ArrayList<PatternLockViewListener> listeners = new ArrayList<>();
    private float fx = -1, fy = -1;
    private OnPatternListener listener;
    private int count = 3, mode = PatternViewMode.CORRECT;
    private int dotColor = 0xFF9E9E9E, lineColor = 0xFF3F51B5, wrongColor = 0xFFF44336;

    public PatternLockView(Context c) {
        this(c, null);
    }

    public PatternLockView(Context c, AttributeSet a) {
        super(c, a);
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeCap(Paint.Cap.ROUND);
        line.setStrokeJoin(Paint.Join.ROUND);
        line.setStrokeWidth(6 * getResources().getDisplayMetrics().density);
    }

    public void setOnPatternListener(OnPatternListener l) { listener = l; }
    public void addPatternLockListener(PatternLockViewListener l) { listeners.add(l); }
    public void removePatternLockListener(PatternLockViewListener l) { listeners.remove(l); }
    public void setLineColor(int c) { lineColor = c; invalidate(); }
    public void setDotColor(int c) { dotColor = c; invalidate(); }
    public void setNormalStateColor(int c) { setDotColor(c); }
    public void setCorrectStateColor(int c) { setLineColor(c); }
    public void setWrongStateColor(int c) { wrongColor = c; invalidate(); }
    public void setViewMode(int m) { mode = m; invalidate(); }
    public int getDotCount() { return count; }

    /** Pontos por linha (3 = 3x3). */
    public void setDotCount(int n) {
        count = Math.max(2, Math.min(9, n));
        sel.clear();
        invalidate();
    }

    public void clearPattern() {
        sel.clear();
        fx = -1;
        fy = -1;
        mode = PatternViewMode.CORRECT;
        invalidate();
        for (PatternLockViewListener l : new ArrayList<>(listeners)) l.onCleared();
    }

    public String getPattern() {
        return PatternLockUtils.patternToString(this, getPatternDots());
    }

    public List<Dot> getPatternDots() {
        ArrayList<Dot> out = new ArrayList<>();
        for (int i : sel) out.add(new Dot(i, count));
        return out;
    }

    @Override
    protected void onMeasure(int w, int h) {
        int width = getDefaultSize(getSuggestedMinimumWidth(), w);
        setMeasuredDimension(width, resolveSize(width, h));
    }

    private float cx(int i) { return getWidth() * (i % count * 2 + 1) / (count * 2f); }
    private float cy(int i) { return getHeight() * (i / count * 2 + 1) / (count * 2f); }

    @Override
    protected void onDraw(Canvas c) {
        float r = Math.min(getWidth(), getHeight()) / (count * 8f);
        int on = mode == PatternViewMode.WRONG ? wrongColor : lineColor;
        line.setColor(on);
        for (int k = 1; k < sel.size(); k++) {
            c.drawLine(cx(sel.get(k - 1)), cy(sel.get(k - 1)), cx(sel.get(k)), cy(sel.get(k)), line);
        }
        if (!sel.isEmpty() && fx >= 0) c.drawLine(cx(sel.get(sel.size() - 1)), cy(sel.get(sel.size() - 1)), fx, fy, line);
        for (int i = 0; i < count * count; i++) {
            boolean s = sel.contains(i);
            dot.setColor(s ? on : dotColor);
            c.drawCircle(cx(i), cy(i), s ? r * 1.4f : r, dot);
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        if (!isEnabled()) return false;
        float hit = Math.min(getWidth(), getHeight()) / (count * 2.7f);
        switch (e.getAction()) {
            case MotionEvent.ACTION_DOWN:
                if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(true);
                sel.clear();
                mode = PatternViewMode.CORRECT;
                for (PatternLockViewListener l : new ArrayList<>(listeners)) l.onStarted();
            case MotionEvent.ACTION_MOVE:
                fx = e.getX();
                fy = e.getY();
                boolean more = false;
                for (int i = 0; i < count * count; i++) {
                    if (!sel.contains(i) && Math.hypot(fx - cx(i), fy - cy(i)) < hit) {
                        sel.add(i);
                        more = true;
                    }
                }
                invalidate();
                if (more) for (PatternLockViewListener l : new ArrayList<>(listeners)) l.onProgress(getPatternDots());
                return true;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                fx = -1;
                fy = -1;
                invalidate();
                if (!sel.isEmpty()) {
                    if (listener != null) listener.onComplete(getPattern());
                    for (PatternLockViewListener l : new ArrayList<>(listeners)) l.onComplete(getPatternDots());
                }
                return true;
        }
        return super.onTouchEvent(e);
    }
}
""";

const patternLockListenerJava = r"""
package criador.widget;

import java.util.List;

public interface PatternLockViewListener {
    void onStarted();
    void onProgress(List<PatternLockView.Dot> pattern);
    void onComplete(List<PatternLockView.Dot> pattern);
    void onCleared();
}
""";

const patternLockUtilsJava = r"""
package criador.widget;

import java.math.BigInteger;
import java.security.MessageDigest;
import java.util.List;
import java.util.Locale;

/** Desenho do PatternLockView como texto, MD5 ou SHA-1 (para guardar a senha). */
public class PatternLockUtils {
    private PatternLockUtils() {}

    public static String patternToString(PatternLockView view, List<?> pattern) {
        if (pattern == null) return "";
        StringBuilder b = new StringBuilder();
        for (Object d : pattern) {
            // pontos do desenho ou uma lista de textos do projeto
            if (d instanceof PatternLockView.Dot) b.append(((PatternLockView.Dot) d).getId());
            else b.append(d);
        }
        return b.toString();
    }

    public static String patternToMD5(PatternLockView view, List<?> pattern) {
        return hash("MD5", patternToString(view, pattern));
    }

    public static String patternToSha1(PatternLockView view, List<?> pattern) {
        return hash("SHA-1", patternToString(view, pattern));
    }

    private static String hash(String how, String text) {
        try {
            byte[] d = MessageDigest.getInstance(how).digest(text.getBytes("UTF-8"));
            return String.format(Locale.US, "%0" + (d.length * 2) + "x", new BigInteger(1, d));
        } catch (Exception e) {
            return "";
        }
    }
}
""";
