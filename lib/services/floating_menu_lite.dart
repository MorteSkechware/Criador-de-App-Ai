/// Menu flutuante (estilo "mod menu") para os apps gerados, sem biblioteca:
/// uma bolinha arrastável que abre/fecha um painel (um layout da própria tela).
/// No modo "apps" ele fica por cima de outros apps (pede a permissão de sobreposição).
const floatingMenuJava = r'''package PKG;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.LinearLayout;
import android.widget.TextView;

public class FloatingMenu {
    public interface Listener {
        void onOpen();
        void onClose();
    }

    private final Activity activity;
    private final View panel;
    private final boolean overApps;
    private final WindowManager wm;
    private final LinearLayout root;
    private final TextView bubble;
    private WindowManager.LayoutParams lp;
    private boolean showing = false;
    private boolean open = false;
    private Listener listener;

    public FloatingMenu(Activity activity, View panel, boolean overApps) {
        this.activity = activity;
        this.panel = panel;
        this.overApps = overApps;
        Context ctx = overApps ? activity.getApplicationContext() : activity;
        this.wm = (WindowManager) ctx.getSystemService(Context.WINDOW_SERVICE);
        if (panel.getParent() != null) ((ViewGroup) panel.getParent()).removeView(panel);
        panel.setVisibility(View.GONE);
        root = new LinearLayout(ctx);
        root.setOrientation(LinearLayout.VERTICAL);
        bubble = new TextView(ctx);
        int s = dp(56);
        LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(s, s);
        blp.setMargins(dp(6), dp(6), dp(6), dp(6));
        bubble.setLayoutParams(blp);
        bubble.setGravity(Gravity.CENTER);
        bubble.setTextColor(Color.WHITE);
        bubble.setTextSize(20);
        bubble.setText("☰");
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.OVAL);
        g.setColor(0xFF2196F3);
        bubble.setBackground(g);
        bubble.setElevation(dp(6));
        root.addView(bubble);
        if (panel.getBackground() == null) {
            GradientDrawable pg = new GradientDrawable();
            pg.setColor(0xF2FFFFFF);
            pg.setCornerRadius(dp(12));
            panel.setBackground(pg);
        }
        root.addView(panel);
        bubble.setOnTouchListener(new View.OnTouchListener() {
            private int x0, y0;
            private float rx, ry;
            private boolean moved;

            @Override
            public boolean onTouch(View v, MotionEvent e) {
                switch (e.getAction()) {
                    case MotionEvent.ACTION_DOWN:
                        x0 = lp.x; y0 = lp.y; rx = e.getRawX(); ry = e.getRawY(); moved = false;
                        v.animate().scaleX(1.12f).scaleY(1.12f).setDuration(120).start();
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        int dx = (int) (e.getRawX() - rx), dy = (int) (e.getRawY() - ry);
                        if (Math.abs(dx) > dp(4) || Math.abs(dy) > dp(4)) moved = true;
                        lp.x = x0 + dx; lp.y = y0 + dy;
                        if (showing) wm.updateViewLayout(root, lp);
                        return true;
                    case MotionEvent.ACTION_UP:
                    case MotionEvent.ACTION_CANCEL:
                        v.animate().scaleX(1f).scaleY(1f).setDuration(120).start();
                        if (!moved) {
                            if (e.getAction() == MotionEvent.ACTION_UP) toggle();
                        } else {
                            // solta: encosta no lado mais perto da tela (fica fácil de achar e não tapa o meio)
                            int w = activity.getResources().getDisplayMetrics().widthPixels;
                            lp.x = lp.x + bubble.getWidth() / 2 < w / 2 ? dp(4) : w - bubble.getWidth() - dp(4);
                            if (showing) wm.updateViewLayout(root, lp);
                        }
                        return true;
                }
                return false;
            }
        });
    }

    private int dp(float v) {
        return (int) (v * activity.getResources().getDisplayMetrics().density + 0.5f);
    }

    public void setListener(Listener l) { listener = l; }

    public void setBubbleText(String t) { bubble.setText(t); }

    public void setBubbleColor(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setShape(GradientDrawable.OVAL);
        g.setColor(color);
        bubble.setBackground(g);
    }

    /** Pode mostrar? No modo "por cima de outros apps", abre a tela de permissão se faltar. */
    public boolean canShow() {
        if (!overApps || Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(activity)) return true;
        try {
            activity.startActivity(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + activity.getPackageName())));
        } catch (Exception ignored) {}
        return false;
    }

    public void show() {
        if (showing || !canShow()) return;
        int type;
        if (overApps) {
            type = Build.VERSION.SDK_INT >= 26 ? WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY : WindowManager.LayoutParams.TYPE_PHONE;
        } else {
            type = WindowManager.LayoutParams.TYPE_APPLICATION_PANEL;
        }
        if (lp == null) {
            lp = new WindowManager.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT, type,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS, PixelFormat.TRANSLUCENT);
            lp.gravity = Gravity.TOP | Gravity.START;
            lp.x = dp(16);
            lp.y = dp(120);
        }
        if (!overApps) lp.token = activity.getWindow().getDecorView().getWindowToken();
        try {
            wm.addView(root, lp);
            showing = true;
        } catch (Exception e) {
            // a janela da tela ainda não está pronta: tenta de novo logo depois
            if (!overApps) activity.getWindow().getDecorView().post(new Runnable() {
                @Override public void run() {
                    if (showing) return;
                    lp.token = activity.getWindow().getDecorView().getWindowToken();
                    try { wm.addView(root, lp); showing = true; } catch (Exception ignored) {}
                }
            });
        }
    }

    public void hide() {
        if (!showing) return;
        try { wm.removeView(root); } catch (Exception ignored) {}
        showing = false;
    }

    public boolean isShowing() { return showing; }

    public boolean isOpen() { return open; }

    public void expand() {
        if (open) return;
        open = true;
        panel.setVisibility(View.VISIBLE);
        // aberto: aceita digitar nos campos do painel
        if (lp != null) lp.flags &= ~WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
        if (showing) wm.updateViewLayout(root, lp);
        if (listener != null) listener.onOpen();
    }

    public void collapse() {
        if (!open) return;
        open = false;
        panel.setVisibility(View.GONE);
        if (lp != null) lp.flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
        if (showing) wm.updateViewLayout(root, lp);
        if (listener != null) listener.onClose();
    }

    public void toggle() {
        if (open) collapse(); else expand();
    }
}
''';
