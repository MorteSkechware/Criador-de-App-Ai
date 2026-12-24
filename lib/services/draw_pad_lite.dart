/// Opções da Área de desenho, guardadas no campo "hint" do componente: "espessura=8; grade; simetria".
class DrawPadOptions {
  const DrawPadOptions({this.width = 8, this.grid = false, this.mirror = false});
  final int width;
  final bool grid, mirror;

  factory DrawPadOptions.of(String v) {
    final parts = v.toLowerCase().split(RegExp(r'[;,]')).map((x) => x.trim()).toSet();
    final w = RegExp(r'espessura\s*=\s*(\d{1,3})').firstMatch(v.toLowerCase());
    return DrawPadOptions(
      width: (int.tryParse(w?.group(1) ?? '') ?? 8).clamp(1, 80),
      grid: parts.contains('grade'),
      mirror: parts.contains('simetria'),
    );
  }

  DrawPadOptions copyWith({int? width, bool? grid, bool? mirror}) =>
      DrawPadOptions(width: width ?? this.width, grid: grid ?? this.grid, mirror: mirror ?? this.mirror);

  String encode() => ['espessura=$width', if (grid) 'grade', if (mirror) 'simetria'].join('; ');
}

/// Área de desenhar com o dedo (assinatura, rabisco, pintura). Uma classe só, sem biblioteca, no pacote do app.
/// As opções vêm do android:tag. No Sketchware Pro o componente é um LinearLayout e [of] põe a área dentro dele,
/// então os mesmos blocos funcionam nos dois.
///
/// Java que desenha direto na imagem (id.canvas.drawText…) precisa dela pronta assim que a tela tem tamanho;
/// sem esse uso ela não é criada, porque ocupa memória.
String drawPadSource(String package, Iterable<String> code) {
  final java = _drawPadJava.replaceFirst('package PKG;', 'package $package;');
  final direct = RegExp(r'\.(bitmap|canvas)\b(?!\s*\()');
  return code.any(direct.hasMatch) ? java.replaceFirst('TELA = false', 'TELA = true') : java;
}

const _drawPadJava = r"""
package PKG;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.RectF;
import android.net.Uri;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.ArrayList;

public class DesenhoView extends View {
    private static class Traco {
        final Path path = new Path();
        int cor;
        float largura;
        boolean borracha, simetria;
    }

    private static final boolean TELA = false;

    /** Imagem embaixo dos tracos (inteira, centralizada). Pode ser trocada direto: area.bitmap = foto; */
    public Bitmap bitmap;
    /** Desenha na imagem por codigo: area.canvas.drawText(...); */
    public Canvas canvas = new Canvas();
    private Bitmap propria;
    private final Paint foto = new Paint(Paint.FILTER_BITMAP_FLAG);

    private final ArrayList<Traco> tracos = new ArrayList<Traco>();
    private final ArrayList<Traco> desfeitos = new ArrayList<Traco>();
    private final Paint pincel = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint guia = new Paint();
    private Traco atual;
    private float ultimoX, ultimoY;
    private int cor = Color.BLACK;
    private float espessura = 8;
    private boolean borracha, simetria, grade;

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
    public void setSimetria(boolean b) { simetria = b; invalidate(); }
    public void setGrade(boolean b) { grade = b; invalidate(); }
    public boolean vazio() { return tracos.isEmpty() && (bitmap == null || bitmap == propria); }

    /** Poe uma imagem embaixo do desenho (null tira). */
    public void setImageBitmap(Bitmap b) {
        // o canvas so escreve em imagem que pode ser mudada
        if (b != null && !b.isMutable()) b = b.copy(Bitmap.Config.ARGB_8888, true);
        bitmap = b;
        canvas = b == null ? new Canvas() : new Canvas(b);
        if (b == null) telaPropria();
        invalidate();
    }

    public void setBitmap(Bitmap b) { setImageBitmap(b); }
    public Bitmap getBitmap() { return imagem(); }

    /** Abre a imagem de um arquivo, de um content:// (galeria) ou da pasta do app. "" tira a imagem. */
    public boolean abrirImagem(String caminho) {
        if (caminho == null || caminho.trim().isEmpty()) {
            setImageBitmap(null);
            return true;
        }
        try {
            BitmapFactory.Options o = new BitmapFactory.Options();
            o.inJustDecodeBounds = true;
            ler(caminho.trim(), o);
            // foto grande entra reduzida, senao falta memoria
            int max = Math.max(getResources().getDisplayMetrics().widthPixels, getResources().getDisplayMetrics().heightPixels);
            int n = 1;
            while (Math.max(o.outWidth, o.outHeight) / (n * 2) >= max) n *= 2;
            o = new BitmapFactory.Options();
            o.inSampleSize = n;
            o.inMutable = true;
            Bitmap b = ler(caminho.trim(), o);
            if (b == null) return false;
            setImageBitmap(b);
            return true;
        } catch (IOException e) {
            return false;
        } catch (SecurityException e) {
            return false;
        }
    }

    private Bitmap ler(String caminho, BitmapFactory.Options o) throws IOException {
        InputStream in;
        if (caminho.startsWith("content:")) {
            in = getContext().getContentResolver().openInputStream(Uri.parse(caminho));
        } else {
            File f = new File(caminho.startsWith("file:") ? Uri.parse(caminho).getPath() : caminho);
            in = new FileInputStream(f.isAbsolute() ? f : new File(getContext().getFilesDir(), caminho));
        }
        if (in == null) return null;
        try {
            return BitmapFactory.decodeStream(in, null, o);
        } finally {
            in.close();
        }
    }

    private void telaPropria() {
        if (!TELA || bitmap != null || getWidth() <= 0 || getHeight() <= 0) return;
        bitmap = propria = Bitmap.createBitmap(getWidth(), getHeight(), Bitmap.Config.ARGB_8888);
        canvas = new Canvas(bitmap);
    }

    @Override
    protected void onSizeChanged(int w, int h, int ow, int oh) {
        super.onSizeChanged(w, h, ow, oh);
        telaPropria();
    }

    private void desenharFoto(Canvas c) {
        if (bitmap == null || bitmap.isRecycled()) return;
        float k = Math.min(getWidth() / (float) bitmap.getWidth(), getHeight() / (float) bitmap.getHeight());
        float w = bitmap.getWidth() * k, h = bitmap.getHeight() * k;
        float x = (getWidth() - w) / 2, y = (getHeight() - h) / 2;
        c.drawBitmap(bitmap, null, new RectF(x, y, x + w, y + h), foto);
    }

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

    /** Apaga os tracos; a imagem aberta continua. */
    public void limpar() {
        if (bitmap != null && bitmap == propria) bitmap.eraseColor(Color.TRANSPARENT);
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
        desenharFoto(c);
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
        desenharFoto(c);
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
        pincel.setColor(t.cor);
        pincel.setStrokeWidth(t.largura);
        c.drawPath(t.path, pincel);
    }
}
""";
