/// Tela de erro amigável dos apps gerados (ideia dos modelos do Sketchware Pro, código próprio do Criador).
/// CriadorApplication pega qualquer erro não tratado e abre a CriadorDebugActivity, que explica o erro
/// em português e deixa copiar o texto completo.
library;

import '../models/app_project.dart';

/// O app gerado leva a tela de erro? Não entra se o projeto já tem a própria classe Application.
bool usesCrashScreen(AppProject p) =>
    p.crashScreen && !p.javaFiles.values.any((c) => RegExp(r'\bextends\s+(android\.app\.)?Application\b').hasMatch(c));

const crashApplicationJava = r'''
package __PKG__;

import android.app.Application;
import android.content.Intent;
import android.util.Log;

/** Abre a tela de erro amigável quando o app trava (gerado pelo Criador de Apps IA). */
public class CriadorApplication extends Application {

    @Override
    public void onCreate() {
        super.onCreate();
        final Thread.UncaughtExceptionHandler original = Thread.getDefaultUncaughtExceptionHandler();
        Thread.setDefaultUncaughtExceptionHandler(new Thread.UncaughtExceptionHandler() {
            @Override
            public void uncaughtException(Thread thread, Throwable error) {
                try {
                    Intent i = new Intent(getApplicationContext(), CriadorDebugActivity.class);
                    i.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
                    i.putExtra("error", Log.getStackTraceString(error));
                    startActivity(i);
                    android.os.Process.killProcess(android.os.Process.myPid());
                    System.exit(1);
                } catch (Throwable t) {
                    if (original != null) original.uncaughtException(thread, error);
                }
            }
        });
    }
}
''';

const crashActivityJava = r'''
package __PKG__;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

/** Tela de erro amigável (gerada pelo Criador de Apps IA). */
public class CriadorDebugActivity extends Activity {

    private static final String[][] DICAS = {
        {"NumberFormatException", "Um texto foi convertido em número, mas não era um número (ex.: campo vazio ou com letras). Confira o bloco \"para número\"."},
        {"NullPointerException", "Algo foi usado antes de existir (um componente, lista ou variável vazia). Confira se o id e a ordem dos blocos estão certos."},
        {"IndexOutOfBoundsException", "A posição pedida não existe na lista (ex.: item 5 numa lista de 3). Confira o tamanho da lista antes de pegar o item."},
        {"ArithmeticException", "Conta impossível, como dividir por zero."},
        {"ClassCastException", "Um valor foi usado como se fosse de outro tipo (ex.: texto como número)."},
        {"ActivityNotFoundException", "A tela ou o app que você tentou abrir não existe no aparelho."},
        {"SecurityException", "Falta uma permissão do Android para fazer isso."},
        {"OutOfMemoryError", "O app usou memória demais (ex.: imagem muito grande)."},
        {"StackOverflowError", "Um bloco chamou a si mesmo sem parar."},
        {"NetworkOnMainThreadException", "Acesso à internet feito na tela principal. Use o bloco de requisição."},
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        final String error = getIntent().getStringExtra("error") == null ? "" : getIntent().getStringExtra("error");
        float dp = getResources().getDisplayMetrics().density;
        int p16 = (int) (16 * dp);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(p16, p16, p16, p16);

        TextView title = new TextView(this);
        title.setText("O app parou por causa de um erro");
        title.setTextSize(20);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        root.addView(title);

        TextView tip = new TextView(this);
        tip.setText(explain(error));
        tip.setTextSize(16);
        tip.setPadding(0, (int) (8 * dp), 0, (int) (8 * dp));
        root.addView(tip);

        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        Button copy = new Button(this);
        copy.setText("Copiar erro");
        copy.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                if (cm != null) cm.setPrimaryClip(ClipData.newPlainText("erro", error));
                Toast.makeText(getApplicationContext(), "Erro copiado", Toast.LENGTH_SHORT).show();
            }
        });
        row.addView(copy);
        Button close = new Button(this);
        close.setText("Fechar");
        close.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                finishAffinity();
            }
        });
        row.addView(close);
        root.addView(row);

        TextView details = new TextView(this);
        details.setText(error);
        details.setTextSize(12);
        details.setTypeface(Typeface.MONOSPACE);
        details.setTextColor(Color.rgb(97, 97, 97));
        details.setTextIsSelectable(true);
        details.setPadding(0, (int) (8 * dp), 0, 0);
        root.addView(details);

        ScrollView scroll = new ScrollView(this);
        scroll.addView(root);
        setContentView(scroll);
    }

    static String explain(String error) {
        for (String[] d : DICAS) {
            if (error.contains(d[0])) return d[1];
        }
        return "Erro inesperado. Copie o texto abaixo e mande para a IA do Criador explicar.";
    }
}
''';

/// Arquivos Java da tela de erro (vazio quando a opção está desligada).
Map<String, String> crashScreenFiles(AppProject p) {
  if (!usesCrashScreen(p)) return const {};
  final path = 'src/${p.packageName.replaceAll('.', '/')}';
  String fill(String code) => code.trimLeft().replaceFirst('package __PKG__;', 'package ${p.packageName};');
  return {
    '$path/CriadorApplication.java': fill(crashApplicationJava),
    '$path/CriadorDebugActivity.java': fill(crashActivityJava),
  };
}
