package javax.lang.model;

/**
 * O Android não tem javax.lang.model. O compilador ECJ só usa
 * SourceVersion.valueOf("RELEASE_12") ao iniciar, para saber se o Java é 12+.
 * Aqui não é: valueOf lança IllegalArgumentException e o ECJ segue normalmente.
 */
public enum SourceVersion {
    RELEASE_0, RELEASE_1, RELEASE_2, RELEASE_3, RELEASE_4, RELEASE_5, RELEASE_6, RELEASE_7, RELEASE_8;

    public static SourceVersion latest() { return RELEASE_8; }

    public static SourceVersion latestSupported() { return RELEASE_8; }
}
