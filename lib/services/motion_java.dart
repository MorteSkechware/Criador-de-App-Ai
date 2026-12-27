import 'dart:convert';

import '../models/app_project.dart';
import '../models/blocks.dart';
import '../models/motion.dart';
import 'codegen.dart';

/// Leva as animações do Estúdio para o app: uma classe Java que desenha (AnimacaoDrawable) e uma classe
/// pequena por animação com os dados dela. Não usa biblioteca, então funciona igual no APK do Criador e no
/// Sketchware Pro (as classes vão no .swb como arquivos Java do projeto).
class MotionJava {
  MotionJava._();

  static const engine = 'AnimacaoDrawable';
  static const _mark = '// animação do Estúdio do Criador: ';

  /// letreiro_loja → AnimLetreiroLoja
  static String className(String name) =>
      'Anim${name.split('_').where((x) => x.isNotEmpty).map((x) => x[0].toUpperCase() + x.substring(1)).join()}';

  /// Dois nomes que dariam a mesma classe (letreiro_2 e letreiro2). Sem diferença de maiúsculas: o cartão do celular não tem.
  static bool taken(Iterable<String> names, String name) => names.any((n) => n.replaceAll('_', '') == name.replaceAll('_', ''));

  static bool uses(AppProject p, AppComponent c) => c.bgImage.isNotEmpty && p.motions.containsKey(c.bgImage) && !p.images.containsKey(c.bgImage);

  /// Põe a animação como fundo da peça.
  /// Sem o setBackgroundTintList, o tema Material pinta o fundo do botão inteiro com a cor do app.
  static String apply(String id, String name) => '$id.setBackground(new ${className(name)}($id.getContext())); $id.setBackgroundTintList(null);';

  /// Nome.java → código (sem "package"; quem grava usa o pacote do app).
  static Map<String, String> files(AppProject p) {
    if (p.motions.isEmpty) return const {};
    return {
      '$engine.java': _engineJava,
      for (final e in p.motions.entries) '${className(e.key)}.java': _dataClass(e.key, e.value),
    };
  }

  static String _dataClass(String name, Motion m) {
    // no app a imagem tem o nome do drawable
    final copy = Motion.fromJson(m.toJson());
    for (final l in copy.layers) {
      l.image = CodeGen.drawableName(l.image);
    }
    final json = copy.encode();
    final b = StringBuffer()
      ..writeln('$_mark$name')
      ..writeln('public class ${className(name)} extends $engine {')
      ..writeln('    public ${className(name)}(android.content.Context context) {')
      ..writeln('        super(context, dados());')
      ..writeln('    }')
      ..writeln()
      ..writeln('    private static String dados() {')
      ..writeln('        StringBuilder s = new StringBuilder();');
    // em pedaços: uma constante de texto do Java não passa de 65535 bytes
    for (var i = 0; i < json.length;) {
      var end = i + 4000 < json.length ? i + 4000 : json.length;
      if (end < json.length && (json.codeUnitAt(end - 1) & 0xFC00) == 0xD800) end--; // não corta um emoji no meio
      b.writeln('        s.append(${CodeGen.javaStr(json.substring(i, end))});');
      i = end;
    }
    b
      ..writeln('        return s.toString();')
      ..writeln('    }')
      ..writeln('}');
    return b.toString();
  }

  /// Num .swb feito pelo Criador: as classes voltam a ser animações do Estúdio e as peças, ligadas a elas.
  static int restore(AppProject p) {
    final byClass = <String, String>{};
    for (final e in p.javaFiles.entries) {
      final name = RegExp('^${RegExp.escape(_mark)}([a-z][a-z0-9_]*)\\s*\$', multiLine: true).firstMatch(e.value)?.group(1);
      if (name == null || e.key != '${className(name)}.java') continue;
      final json = StringBuffer();
      for (final m in RegExp(r's\.append\(("(?:\\.|[^"\\])*")\);').allMatches(e.value)) {
        try {
          json.write(jsonDecode(m[1]!));
        } catch (_) {}
      }
      final motion = Motion.tryParse(json.toString());
      if (motion == null) continue;
      p.motions[name] = motion;
      byClass[className(name)] = name;
    }
    if (byClass.isEmpty) return 0;
    for (final c in byClass.keys) {
      p.javaFiles.remove('$c.java');
    }
    // alguém pode ter usado a classe por conta própria em outro arquivo Java: o motor é gerado de novo de qualquer jeito
    p.javaFiles.remove('$engine.java');
    for (final s in p.screens) {
      s.onOpen.removeWhere((a) {
        if (a.block?.op != 'addSourceDirectly') return false;
        final code = '${a.block!.params.firstOrNull ?? ''}'.trim();
        final m = RegExp(r'^([A-Za-z_]\w*)\.setBackground\(new (Anim\w+)\(\1\.getContext\(\)\)\);(?: \1\.setBackgroundTintList\(null\);)?$').firstMatch(code);
        final name = byClass[m?.group(2)];
        final c = m == null ? null : s.find(m.group(1)!);
        if (name == null || c == null) return false;
        c.bgImage = name;
        return true;
      });
    }
    return byClass.length;
  }

  // ---------------------------------------------------------------------------
  // Blocos que só o Criador tem: vão no .swb como blocos personalizados, com o mesmo código
  // ---------------------------------------------------------------------------
  static const blockOps = {'animarEfeito', 'pararEfeito', 'textoDegrade'};

  /// Troca os nomes ("Zoom", "Suave") pelo Java deles: no Sketchware Pro o valor entra cru no código.
  static void toSketchware(Block b) {
    if (b.op != 'animarEfeito') return;
    if (b.params.length > 1 && b.params[1] is String) {
      final n = EntryEffect.nameOf(b.params[1] as String);
      if (n != null) b.params[1] = EntryEffect.presets[n]!.java;
    }
    if (b.params.length > 4 && b.params[4] is String) {
      final c = MotionCurve.parse(b.params[4] as String);
      if (c != null) b.params[4] = c.java;
    }
  }

  static const _engineJava = r'''
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.PorterDuff;
import android.graphics.RadialGradient;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.graphics.drawable.Animatable;
import android.graphics.drawable.Drawable;
import android.os.SystemClock;
import android.view.animation.BounceInterpolator;
import android.view.animation.Interpolator;
import android.view.animation.PathInterpolator;
import java.util.ArrayList;
import org.json.JSONArray;
import org.json.JSONObject;

/** Desenha uma animação em camadas. Só pede o próximo quadro enquanto está sendo desenhada. */
public class AnimacaoDrawable extends Drawable implements Animatable {
    private static final float LARGURA = 320f;

    private final ArrayList<Camada> camadas = new ArrayList<Camada>();
    private final Paint tinta = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF area = new RectF();
    private float altura = 160f;
    private long duracao = 3000;
    private boolean repete = true;
    private boolean rodando = true;
    private long inicio = -1;
    private int opacidade = 255;

    public AnimacaoDrawable(Context context, String json) {
        try {
            JSONObject o = new JSONObject(json);
            altura = (float) o.optDouble("height", 160);
            duracao = Math.max(1, o.optLong("duration", 3000));
            repete = o.optBoolean("loop", true);
            JSONArray l = o.getJSONArray("layers");
            for (int i = 0; i < l.length(); i++) {
                Camada c = new Camada(context, l.getJSONObject(i));
                if (c.visivel) camadas.add(c);
            }
        } catch (Exception e) {
            e.printStackTrace();
        }
    }

    @Override public void start() { inicio = -1; rodando = true; invalidateSelf(); }
    @Override public void stop() { rodando = false; }
    @Override public boolean isRunning() { return rodando; }
    @Override public void setAlpha(int alpha) { opacidade = alpha; invalidateSelf(); }
    @Override public int getAlpha() { return opacidade; }
    @Override public void setColorFilter(ColorFilter filtro) { tinta.setColorFilter(filtro); invalidateSelf(); }
    @Override public int getOpacity() { return PixelFormat.TRANSLUCENT; }

    @Override
    public boolean setVisible(boolean visivel, boolean recomeca) {
        boolean mudou = super.setVisible(visivel, recomeca);
        if (visivel && (mudou || recomeca)) invalidateSelf();
        return mudou;
    }

    @Override
    public void draw(Canvas canvas) {
        if (getBounds().isEmpty()) return;
        long agora = SystemClock.uptimeMillis();
        if (inicio < 0) inicio = agora;
        long t = agora - inicio;
        if (repete) {
            t = t % duracao;
        } else if (t >= duracao) {
            t = duracao;
            rodando = false;
        }
        canvas.save();
        canvas.clipRect(getBounds());
        canvas.translate(getBounds().exactCenterX(), getBounds().exactCenterY());
        float escala = Math.min(getBounds().width() / LARGURA, getBounds().height() / altura);
        for (int i = 0; i < camadas.size(); i++) {
            Camada c = camadas.get(i);
            c.calcular(t);
            canvas.save();
            if (c.tipo.equals("background")) {
                area.set(-getBounds().width() / 2f, -getBounds().height() / 2f, getBounds().width() / 2f, getBounds().height() / 2f);
            } else {
                canvas.scale(escala, escala);
                canvas.translate(c.x + c.kx, c.y + c.ky);
                canvas.rotate(c.giro + c.kr);
                canvas.scale(c.escala * c.ks, c.escala * c.ks);
                area.set(-c.w / 2f, -c.h / 2f, c.w / 2f, c.h / 2f);
            }
            float a = c.alfa * c.ka * opacidade / 255f;
            if (a > 0.003f) c.desenhar(canvas, tinta, area, a);
            canvas.restore();
        }
        canvas.restore();
        if (rodando) invalidateSelf();
    }

    private static int cor(JSONObject o, String nome) {
        try {
            return Color.parseColor(o.optString(nome, "#00000000"));
        } catch (Exception e) {
            return 0;
        }
    }

    private static int comAlfa(int cor, float a) {
        return (cor & 0x00FFFFFF) | (Math.min(255, Math.max(0, Math.round((cor >>> 24) * a))) << 24);
    }

    /** Lugar da camada num instante. */
    private static class Quadro {
        long t;
        float x, y, s, r, a;
        Interpolator curva;

        Quadro(JSONObject o) {
            t = o.optLong("t");
            x = (float) o.optDouble("x", 0);
            y = (float) o.optDouble("y", 0);
            s = (float) o.optDouble("s", 1);
            r = (float) o.optDouble("r", 0);
            a = (float) o.optDouble("a", 1);
            JSONArray c = o.optJSONArray("c");
            if (c != null && c.length() == 4) {
                curva = new PathInterpolator((float) c.optDouble(0), (float) c.optDouble(1), (float) c.optDouble(2), (float) c.optDouble(3));
            } else {
                curva = new BounceInterpolator();
            }
        }
    }

    private static class Traco {
        final Path caminho = new Path();
        int cor;
        float largura;

        Traco(JSONObject o) {
            cor = cor(o, "color");
            largura = (float) o.optDouble("w", 5);
            JSONArray p = o.optJSONArray("p");
            int n = p == null ? 0 : p.length() / 2;
            if (n == 0) return;
            float x = (float) p.optDouble(0), y = (float) p.optDouble(1);
            caminho.moveTo(x, y);
            if (n == 1) caminho.lineTo(x + 0.1f, y);
            for (int i = 1; i < n; i++) {
                float px = (float) p.optDouble(i * 2), py = (float) p.optDouble(i * 2 + 1);
                caminho.quadTo(x, y, (x + px) / 2f, (y + py) / 2f);
                x = px;
                y = py;
            }
            caminho.lineTo(x, y);
        }

        private static int cor(JSONObject o, String nome) { return AnimacaoDrawable.cor(o, nome); }
    }

    private static class Camada {
        final String tipo;
        final boolean visivel, oval;
        final float x, y, escala, giro, alfa, w, h, borda, tamanho, espaco, sombra, sombraY;
        final int c1, c2, c3, corBorda, corSombra;
        final String direcao;
        final String[] linhas;
        final float[] cantos = new float[8];
        final ArrayList<Quadro> quadros = new ArrayList<Quadro>();
        final ArrayList<Traco> tracos = new ArrayList<Traco>();
        final Path forma = new Path();
        Typeface fonte;
        Drawable imagem;
        Shader degrade;
        float degradeW = -1, degradeH = -1;
        float kx, ky, ks = 1, kr, ka = 1;

        Camada(Context context, JSONObject o) {
            tipo = o.optString("kind");
            visivel = o.optBoolean("visible", true);
            oval = o.optBoolean("oval", false);
            x = (float) o.optDouble("x", 0);
            y = (float) o.optDouble("y", 0);
            escala = (float) o.optDouble("scale", 1);
            giro = (float) o.optDouble("rotation", 0);
            alfa = (float) o.optDouble("alpha", 1);
            w = (float) o.optDouble("w", 260);
            h = (float) o.optDouble("h", 90);
            borda = (float) o.optDouble("stroke", 0);
            tamanho = (float) o.optDouble("size", 34);
            espaco = (float) o.optDouble("spacing", 0);
            sombra = (float) o.optDouble("shadow", 0);
            sombraY = (float) o.optDouble("shadowY", 0);
            c1 = cor(o, "c1");
            c2 = cor(o, "c2");
            c3 = cor(o, "c3");
            corBorda = cor(o, "strokeColor");
            corSombra = cor(o, "shadowColor");
            direcao = o.optString("dir", "TL_BR");
            linhas = o.optString("text", "").split("\n", -1);
            JSONArray c = o.optJSONArray("corners");
            for (int i = 0; i < 8; i++) cantos[i] = c == null ? 0 : (float) c.optDouble(i / 2, 0);
            JSONArray q = o.optJSONArray("keys");
            for (int i = 0; q != null && i < q.length(); i++) quadros.add(new Quadro(q.optJSONObject(i)));
            JSONArray r = o.optJSONArray("strokes");
            for (int i = 0; r != null && i < r.length(); i++) tracos.add(new Traco(r.optJSONObject(i)));
            if (tipo.equals("image")) {
                try {
                    int id = context.getResources().getIdentifier(o.optString("image"), "drawable", context.getPackageName());
                    if (id != 0) imagem = context.getResources().getDrawable(id, context.getTheme()).mutate();
                    int cor = cor(o, "tint");
                    if (imagem != null && cor != 0) imagem.setColorFilter(cor, PorterDuff.Mode.SRC_IN);
                } catch (Exception e) {
                    e.printStackTrace();
                }
            }
            if (tipo.equals("text")) {
                String nome = o.optString("font", "sans-serif");
                int estilo = (o.optBoolean("bold", true) ? Typeface.BOLD : 0) | (o.optBoolean("italic", false) ? Typeface.ITALIC : 0);
                try {
                    if (nome.startsWith("projeto:")) {
                        fonte = Typeface.create(Typeface.createFromAsset(context.getAssets(), "fonts/" + nome.substring(8) + ".ttf"), estilo);
                    }
                } catch (Exception e) {
                    fonte = null;
                }
                if (fonte == null) fonte = Typeface.create(nome.startsWith("projeto:") ? "sans-serif" : nome, estilo);
            }
        }

        void calcular(long t) {
            int n = quadros.size();
            if (n == 0) return;
            Quadro a = quadros.get(0), b = a;
            float f = 0;
            if (t >= quadros.get(n - 1).t) {
                a = b = quadros.get(n - 1);
            } else if (t > a.t) {
                int i = 0;
                while (i < n - 2 && quadros.get(i + 1).t <= t) i++;
                a = quadros.get(i);
                b = quadros.get(i + 1);
                f = b.curva.getInterpolation((t - a.t) / (float) Math.max(1, b.t - a.t));
            }
            kx = a.x + (b.x - a.x) * f;
            ky = a.y + (b.y - a.y) * f;
            ks = a.s + (b.s - a.s) * f;
            kr = a.r + (b.r - a.r) * f;
            ka = Math.min(1f, Math.max(0f, a.a + (b.a - a.a) * f));
        }

        private Shader degrade(float w, float h) {
            if (degrade == null || degradeW != w || degradeH != h) {
                float x0 = 0, y0 = 0, x1 = 1, y1 = 1;
                if (direcao.equals("LEFT_RIGHT")) { y1 = 0; }
                else if (direcao.equals("RIGHT_LEFT")) { x0 = 1; x1 = 0; y1 = 0; }
                else if (direcao.equals("TOP_BOTTOM")) { x1 = 0; }
                else if (direcao.equals("BOTTOM_TOP")) { y0 = 1; x1 = 0; y1 = 0; }
                else if (direcao.equals("BL_TR")) { y0 = 1; y1 = 0; }
                else if (direcao.equals("BR_TL")) { x0 = 1; y0 = 1; x1 = 0; y1 = 0; }
                else if (direcao.equals("TR_BL")) { x0 = 1; x1 = 0; }
                int[] cores = c2 == 0 ? new int[] {c1, c3} : new int[] {c1, c2, c3};
                degrade = new LinearGradient((x0 - 0.5f) * w, (y0 - 0.5f) * h, (x1 - 0.5f) * w, (y1 - 0.5f) * h, cores, null, Shader.TileMode.CLAMP);
                degradeW = w;
                degradeH = h;
            }
            return degrade;
        }

        /** Preenche com o degradê (o alfa da tinta vale para o degradê inteiro). */
        private void encher(Paint p, float w, float h, float a) {
            p.setStyle(Paint.Style.FILL);
            p.setColor(comAlfa(0xFF000000, a));
            p.setShader(degrade(w, h));
        }

        private static void contorno(Canvas canvas, Paint p, Path caminho, float largura, int cor, float a) {
            p.setShader(null);
            p.setStyle(Paint.Style.STROKE);
            p.setStrokeJoin(Paint.Join.ROUND);
            p.setStrokeCap(Paint.Cap.ROUND);
            p.setStrokeWidth(largura);
            p.setColor(comAlfa(cor, a));
            canvas.drawPath(caminho, p);
        }

        void desenhar(Canvas canvas, Paint p, RectF r, float a) {
            if (tipo.equals("background")) {
                encher(p, r.width(), r.height(), a);
                canvas.drawRect(r, p);
            } else if (tipo.equals("shape")) {
                forma.reset();
                if (oval) forma.addOval(r, Path.Direction.CW);
                else forma.addRoundRect(r, cantos, Path.Direction.CW);
                encher(p, r.width(), r.height(), a);
                canvas.drawPath(forma, p);
                if (borda > 0) contorno(canvas, p, forma, borda, corBorda, a);
            } else if (tipo.equals("glow")) {
                if (degrade == null) degrade = new RadialGradient(0, 0, 1, c1, c1 & 0x00FFFFFF, Shader.TileMode.CLAMP);
                canvas.scale(w / 2f, h / 2f);
                p.setStyle(Paint.Style.FILL);
                p.setColor(comAlfa(0xFF000000, a));
                p.setShader(degrade);
                canvas.drawCircle(0, 0, 1, p);
            } else if (tipo.equals("draw")) {
                for (int i = 0; i < tracos.size(); i++) {
                    Traco t = tracos.get(i);
                    contorno(canvas, p, t.caminho, t.largura, t.cor, a);
                }
            } else if (tipo.equals("image")) {
                if (imagem == null) return;
                float iw = imagem.getIntrinsicWidth(), ih = imagem.getIntrinsicHeight();
                float f = iw > 0 && ih > 0 ? Math.min(w / iw, h / ih) : 0;
                float mw = f > 0 ? iw * f / 2f : w / 2f, mh = f > 0 ? ih * f / 2f : h / 2f;
                // em pontos inteiros e depois encolhida: setBounds não aceita fração
                canvas.scale(0.1f, 0.1f);
                imagem.setBounds(Math.round(-mw * 10), Math.round(-mh * 10), Math.round(mw * 10), Math.round(mh * 10));
                imagem.setAlpha(Math.round(a * 255));
                imagem.draw(canvas);
            } else if (tipo.equals("text")) {
                texto(canvas, p, a);
            }
            p.setShader(null);
        }

        private void texto(Canvas canvas, Paint p, float a) {
            p.setShader(null);
            p.setTypeface(fonte);
            p.setTextSize(tamanho);
            p.setLetterSpacing(espaco);
            p.setTextAlign(Paint.Align.CENTER);
            p.setStyle(Paint.Style.FILL);
            float largura = 1;
            for (int i = 0; i < linhas.length; i++) largura = Math.max(largura, p.measureText(linhas[i]));
            if (sombra > 0) {
                p.setColor(comAlfa(c1, a));
                p.setShadowLayer(sombra, 0, sombraY, comAlfa(corSombra, a));
                escrever(canvas, p);
            }
            p.clearShadowLayer();
            if (borda > 0) {
                p.setStyle(Paint.Style.STROKE);
                p.setStrokeJoin(Paint.Join.ROUND);
                p.setStrokeWidth(borda * 2);
                p.setColor(comAlfa(corBorda, a));
                escrever(canvas, p);
            }
            encher(p, largura, tamanho * 1.15f * linhas.length, a);
            escrever(canvas, p);
        }

        private void escrever(Canvas canvas, Paint p) {
            float meio = -(p.ascent() + p.descent()) / 2f;
            for (int i = 0; i < linhas.length; i++) {
                canvas.drawText(linhas[i], 0, meio + (i - (linhas.length - 1) / 2f) * tamanho * 1.15f, p);
            }
        }
    }
}
''';
}
