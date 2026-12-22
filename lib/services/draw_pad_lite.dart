/// Opções da Área de desenho, guardadas no campo "hint" do componente: "espessura=8; grade; simetria; brilho".
class DrawPadOptions {
  const DrawPadOptions({this.width = 8, this.grid = false, this.mirror = false, this.glow = false});
  final int width;
  final bool grid, mirror, glow;

  factory DrawPadOptions.of(String v) {
    final parts = v.toLowerCase().split(RegExp(r'[;,]')).map((x) => x.trim()).toSet();
    final w = RegExp(r'espessura\s*=\s*(\d{1,3})').firstMatch(v.toLowerCase());
    return DrawPadOptions(
      width: (int.tryParse(w?.group(1) ?? '') ?? 8).clamp(1, 80),
      grid: parts.contains('grade'),
      mirror: parts.contains('simetria'),
      glow: parts.contains('brilho'),
    );
  }

  DrawPadOptions copyWith({int? width, bool? grid, bool? mirror, bool? glow}) =>
      DrawPadOptions(width: width ?? this.width, grid: grid ?? this.grid, mirror: mirror ?? this.mirror, glow: glow ?? this.glow);

  String encode() => ['espessura=$width', if (grid) 'grade', if (mirror) 'simetria', if (glow) 'brilho'].join('; ');
}

/// Área de desenhar com o dedo (assinatura, rabisco, pintura). Uma classe só, sem biblioteca, no pacote do app.
/// As opções vêm do android:tag. No Sketchware Pro o componente é um LinearLayout e [of] põe a área dentro dele,
/// então os mesmos blocos funcionam nos dois.
const drawPadJava = r"""
package PKG;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import java.io.File;
import java.io.FileOutputStream;
import java.util.ArrayList;

public class DesenhoView extends View {
    private static class Traco {
        final Path path = new Path();
        int cor;
        float largura;
        boolean borracha, brilho, simetria;
    }

    private final ArrayList<Traco> tracos = new ArrayList<Traco>();
    private final ArrayList<Traco> desfeitos = new ArrayList<Traco>();
    private final Paint pincel = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint guia = new Paint();
    private Traco atual;
    private float ultimoX, ultimoY;
    private int cor = Color.BLACK;
    private float espessura = 8;
    private boolean borracha, simetria, grade, brilho;

    public DesenhoView(Context c) {
        this(c, null);
    }

    public DesenhoView(Context c, AttributeSet a) {
        super(c, a);
        pincel.setStyle(Paint.Style.STROKE);
        pincel.setStrokeCap(Paint.Cap.ROUND);
        pincel.setStrokeJoin(Paint.Join.ROUND);
        guia.setColor(0x33808080);
        guia.setStrokeWidth(Math.max(1, dp(1)));
        configurar(getTag());
    }

    /** A área de desenho desta view; num layout vazio, cria uma dentro dele. */
    public static DesenhoView of(View v) {
        if (v instanceof DesenhoView) return (DesenhoView) v;
        ViewGroup g = (ViewGroup) v;
        for (int i = 0; i < g.getChildCount(); i++) {
            if (g.getChildAt(i) instanceof DesenhoView) return (DesenhoView) g.getChildAt(i);
        }
        DesenhoView d = new DesenhoView(v.getContext());
        d.configurar(v.getTag());
        g.addView(d, new ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        return d;
    }

    private void configurar(Object tag) {
        if (tag == null) return;
        for (String p : String.valueOf(tag).split(";")) {
            p = p.trim();
            try {
                if (p.startsWith("espessura=")) espessura = Float.parseFloat(p.substring(10));
                else if (p.startsWith("cor=")) cor = Color.parseColor(p.substring(4));
                else if (p.equals("grade")) grade = true;
                else if (p.equals("simetria")) simetria = true;
                else if (p.equals("brilho")) brilho = true;
            } catch (IllegalArgumentException e) {
                // valor torto no layout: fica o padrao
            }
        }
    }

    private float dp(float v) {
        return v * getResources().getDisplayMetrics().density;
    }

    public void setCor(int c) { cor = c; borracha = false; }
    public void setEspessura(double e) { espessura = (float) Math.max(1, e); }
    public void setBorracha(boolean b) { borracha = b; }
    public void setBrilho(boolean b) { brilho = b; }
    public void setSimetria(boolean b) { simetria = b; invalidate(); }
    public void setGrade(boolean b) { grade = b; invalidate(); }
    public boolean vazio() { return tracos.isEmpty(); }

    public void desfazer() {
        if (tracos.isEmpty()) return;
        desfeitos.add(tracos.remove(tracos.size() - 1));
        invalidate();
    }

    public void refazer() {
        if (desfeitos.isEmpty()) return;
        tracos.add(desfeitos.remove(desfeitos.size() - 1));
        invalidate();
    }

    public void limpar() {
        tracos.clear();
        desfeitos.clear();
        atual = null;
        invalidate();
    }

    /** O desenho com o fundo da area, sem a grade; null antes de a tela aparecer. */
    public Bitmap imagem() {
        if (getWidth() <= 0 || getHeight() <= 0) return null;
        Bitmap b = Bitmap.createBitmap(getWidth(), getHeight(), Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        if (getBackground() != null) getBackground().draw(c);
        else if (getParent() instanceof View && ((View) getParent()).getBackground() != null) ((View) getParent()).getBackground().draw(c);
        desenharTracos(c);
        return b;
    }

    /** Salva em PNG. Nome sem pasta vai para a pasta do app (nao precisa de permissao). Devolve o caminho, ou "" se falhou. */
    public String salvarPng(String caminho) {
        Bitmap b = imagem();
        if (b == null) return "";
        File f = new File(caminho);
        if (!f.isAbsolute()) f = new File(getContext().getFilesDir(), caminho);
        if (!f.getName().contains(".")) f = new File(f.getPath() + ".png");
        if (f.getParentFile() != null) f.getParentFile().mkdirs();
        try {
            FileOutputStream o = new FileOutputStream(f);
            try {
                return b.compress(Bitmap.CompressFormat.PNG, 100, o) ? f.getPath() : "";
            } finally {
                o.close();
            }
        } catch (java.io.IOException e) {
            return "";
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        if (!isEnabled()) return false;
        float x = e.getX(), y = e.getY();
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                // dentro de uma tela que rola, o dedo desenha em vez de rolar
                if (getParent() != null) getParent().requestDisallowInterceptTouchEvent(true);
                atual = new Traco();
                atual.cor = cor;
                atual.largura = dp(borracha ? espessura * 2 : espessura);
                atual.borracha = borracha;
                atual.brilho = brilho && !borracha;
                atual.simetria = simetria;
                atual.path.moveTo(x, y);
                atual.path.lineTo(x + 0.1f, y);
                ultimoX = x;
                ultimoY = y;
                desfeitos.clear();
                tracos.add(atual);
                break;
            case MotionEvent.ACTION_MOVE:
                if (atual == null) return true;
                for (int i = 0; i < e.getHistorySize(); i++) ponto(e.getHistoricalX(i), e.getHistoricalY(i));
                ponto(x, y);
                break;
            case MotionEvent.ACTION_UP:
                if (atual != null) atual.path.lineTo(x, y);
                atual = null;
                performClick();
                break;
            case MotionEvent.ACTION_CANCEL:
                atual = null;
                break;
        }
        invalidate();
        return true;
    }

    private void ponto(float x, float y) {
        atual.path.quadTo(ultimoX, ultimoY, (x + ultimoX) / 2, (y + ultimoY) / 2);
        ultimoX = x;
        ultimoY = y;
    }

    @Override
    public boolean performClick() {
        return super.performClick();
    }

    @Override
    protected void onDraw(Canvas c) {
        super.onDraw(c);
        if (grade) {
            float passo = dp(24);
            for (float x = passo; x < getWidth(); x += passo) c.drawLine(x, 0, x, getHeight(), guia);
            for (float y = passo; y < getHeight(); y += passo) c.drawLine(0, y, getWidth(), y, guia);
        }
        if (simetria) c.drawLine(getWidth() / 2f, 0, getWidth() / 2f, getHeight(), guia);
        desenharTracos(c);
    }

    private void desenharTracos(Canvas c) {
        // camada separada: a borracha apaga o desenho, nao o fundo
        int camada = c.saveLayer(0, 0, getWidth(), getHeight(), null);
        for (Traco t : tracos) {
            traco(c, t);
            if (t.simetria) {
                c.save();
                c.scale(-1, 1, getWidth() / 2f, 0);
                traco(c, t);
                c.restore();
            }
        }
        c.restoreToCount(camada);
    }

    private void traco(Canvas c, Traco t) {
        pincel.setXfermode(t.borracha ? new PorterDuffXfermode(PorterDuff.Mode.CLEAR) : null);
        if (t.brilho) {
            pincel.setColor((t.cor & 0xFFFFFF) | 0x47000000);
            pincel.setStrokeWidth(t.largura * 2.3f);
            c.drawPath(t.path, pincel);
        }
        pincel.setColor(t.cor);
        pincel.setStrokeWidth(t.largura);
        c.drawPath(t.path, pincel);
    }
}
""";
