import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.security.PublicKey;
import java.security.Signature;
import java.security.spec.PKCS8EncodedKeySpec;
import java.security.spec.X509EncodedKeySpec;
import java.util.HexFormat;

/*
 * ZombieBuddy .zbs signer (no Gradle). JDK 15+ built-in Ed25519.
 * Format read from ZombieBuddy's ZBSVerifier + doc/ModSigning.md:
 *   message  = "ZBS:<SteamID64>:<sha256 of jar, lowercase hex>"
 *   jar.zbs  = "ZBS\nSteamID64:<id>\nSignature:<128 hex>\n"
 *   public key on Steam profile = "JavaModZBS:<64 hex raw Ed25519 key>"
 *
 *   java ZbsSign.java keygen <keyDir>                  -> keyDir/ed25519-private.der (PKCS8), ed25519-public.der (X.509)
 *   java ZbsSign.java sign <keyDir> <steamId64> <jar>  -> <jar>.zbs, self-verified
 *   java ZbsSign.java pub <keyDir>                     -> prints JavaModZBS:<hex>
 *   java ZbsSign.java verify <pubHex> <steamId64> <jar> -> exit 0 when <jar>.zbs is valid (release check)
 * The private key never goes in the repo or a zip.
 */
public class ZbsSign {
    public static void main(String[] a) throws Exception {
        if (a.length >= 2 && a[0].equals("keygen")) {
            Path dir = Path.of(a[1]);
            Path priv = dir.resolve("ed25519-private.der");
            if (Files.exists(priv)) throw new IllegalStateException("key already exists, not overwriting: " + priv);
            Files.createDirectories(dir);
            KeyPair kp = KeyPairGenerator.getInstance("Ed25519").generateKeyPair();
            Files.write(priv, kp.getPrivate().getEncoded());
            Files.write(dir.resolve("ed25519-public.der"), kp.getPublic().getEncoded());
            System.out.println("JavaModZBS:" + rawHex(kp.getPublic()));
        } else if (a.length >= 2 && a[0].equals("pub")) {
            System.out.println("JavaModZBS:" + rawHex(loadPublic(Path.of(a[1]))));
        } else if (a.length >= 4 && a[0].equals("sign")) {
            Path dir = Path.of(a[1]);
            String sid = a[2];
            if (!sid.matches("\\d{17}")) throw new IllegalArgumentException("SteamID64 must be 17 digits");
            Path jar = Path.of(a[3]);
            String hash = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(jar)));
            byte[] msg = ("ZBS:" + sid + ":" + hash).getBytes(StandardCharsets.UTF_8);
            PrivateKey priv = KeyFactory.getInstance("Ed25519")
                .generatePrivate(new PKCS8EncodedKeySpec(Files.readAllBytes(dir.resolve("ed25519-private.der"))));
            Signature s = Signature.getInstance("Ed25519");
            s.initSign(priv);
            s.update(msg);
            byte[] sig = s.sign();
            Signature v = Signature.getInstance("Ed25519");
            v.initVerify(loadPublic(dir));
            v.update(msg);
            if (!v.verify(sig)) throw new IllegalStateException("self-check failed: public key does not match private key");
            Path zbs = Path.of(jar.toString() + ".zbs");
            Files.writeString(zbs, "ZBS\nSteamID64:" + sid + "\nSignature:" + HexFormat.of().formatHex(sig) + "\n");
            System.out.println("signed " + jar.getFileName() + " sha256=" + hash);
        } else if (a.length >= 4 && a[0].equals("verify")) {
            byte[] raw = HexFormat.of().parseHex(a[1]);
            if (raw.length != 32) throw new IllegalArgumentException("public key must be 64 hex");
            String sid = a[2];
            Path jar = Path.of(a[3]);
            Path zbs = Path.of(jar.toString() + ".zbs");
            String sigHex = null, fileSid = null;
            java.util.List<String> lines = Files.readAllLines(zbs, StandardCharsets.UTF_8);
            if (lines.isEmpty() || !lines.get(0).trim().equals("ZBS")) throw new IllegalStateException(".zbs first line must be ZBS");
            for (String l : lines) {
                l = l.trim();
                if (l.startsWith("SteamID64:")) fileSid = l.substring(10);
                if (l.startsWith("Signature:")) sigHex = l.substring(10);
            }
            if (!sid.equals(fileSid)) { System.out.println("signed by " + fileSid + ", not " + sid); System.exit(1); }
            String hash = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(jar)));
            byte[] msg = ("ZBS:" + sid + ":" + hash).getBytes(StandardCharsets.UTF_8);
            byte[] x509 = new byte[44];
            byte[] head = HexFormat.of().parseHex("302a300506032b6570032100");
            System.arraycopy(head, 0, x509, 0, 12);
            System.arraycopy(raw, 0, x509, 12, 32);
            PublicKey pub = KeyFactory.getInstance("Ed25519").generatePublic(new X509EncodedKeySpec(x509));
            Signature v = Signature.getInstance("Ed25519");
            v.initVerify(pub);
            v.update(msg);
            boolean ok = sigHex != null && v.verify(HexFormat.of().parseHex(sigHex));
            System.out.println(ok ? "signature ok" : "signature does NOT match the jar (rebuild with build.ps1)");
            System.exit(ok ? 0 : 1);
        } else {
            System.out.println("usage: keygen <dir> | pub <dir> | sign <dir> <steamId64> <jar> | verify <pubHex> <steamId64> <jar>");
            System.exit(2);
        }
    }

    static PublicKey loadPublic(Path dir) throws Exception {
        return KeyFactory.getInstance("Ed25519")
            .generatePublic(new X509EncodedKeySpec(Files.readAllBytes(dir.resolve("ed25519-public.der"))));
    }

    // X.509 Ed25519 = 12-byte header + 32-byte raw key
    static String rawHex(PublicKey k) {
        byte[] enc = k.getEncoded();
        byte[] raw = new byte[32];
        System.arraycopy(enc, enc.length - 32, raw, 0, 32);
        return HexFormat.of().formatHex(raw);
    }
}
