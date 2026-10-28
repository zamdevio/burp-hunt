/*
 * Decompiled with CFR 0.152.
 */
package com.burp.loader;

import java.awt.Color;
import java.awt.Cursor;
import java.awt.Dimension;
import java.awt.event.ComponentAdapter;
import java.awt.event.ComponentEvent;
import java.awt.event.MouseAdapter;
import java.awt.event.MouseEvent;
import java.awt.event.MouseListener;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.URL;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.OpenOption;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.security.SecureRandom;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Properties;
import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509TrustManager;
import javax.swing.BorderFactory;
import javax.swing.JButton;
import javax.swing.JCheckBox;
import javax.swing.JFrame;
import javax.swing.JLabel;
import javax.swing.JOptionPane;
import javax.swing.JPanel;
import javax.swing.JTextArea;
import javax.swing.JTextField;
import javax.swing.SwingUtilities;
import javax.swing.UIManager;
import javax.swing.event.DocumentEvent;
import javax.swing.event.DocumentListener;

public class KeygenForm {
    private static final String Version = "v1.14";
    /** Last successfully resolved Java path — avoids repeating lookup/verify logs. */
    private static String cachedJavaPath = null;
    private static JFrame frame;
    private static JButton btn_run;
    private static JTextField text_cmd;
    private static JTextField text_license_text;
    private static JTextArea text_license;
    private static JTextArea request;
    private static JTextArea response;
    private static JLabel label0_1;
    private static JPanel panel1;
    private static JPanel panel2;
    private static JPanel panel3;
    private static JCheckBox check_autorun;
    private static JCheckBox check_ignore;
    private static String LatestVersion;
    private static final String DownloadURL = "https://portswigger.net/burp/releases/download?product=desktop&type=Jar&version=";
    private static final String ConfigFileName = ".burp.config.ini";
    /** Absolute path from -p/--project-file or BURPSUITE_PROJECT_FILE (loader-validated). */
    private static String projectFilePath;

    public static BufferedReader execCommand(String[] stringArray) {
        try {
            Process process = new ProcessBuilder(stringArray).start();
            return new BufferedReader(new InputStreamReader(process.getErrorStream()));
        }
        catch (Exception exception) {
            return null;
        }
    }

    private static int getJavaVersion(String string) {
        String string2;
        String[] stringArray = new String[]{string, "-version"};
        BufferedReader bufferedReader = KeygenForm.execCommand(stringArray);
        if (bufferedReader == null) {
            return 0;
        }
        do {
            try {
                string2 = bufferedReader.readLine();
            }
            catch (IOException iOException) {
                return 0;
            }
            if (string2 != null) continue;
            System.out.println("Warning: cannot get Java version of '" + string + "'!");
            return 0;
        } while (!string2.contains("version"));
        String[] stringArray2 = string2.split("\"")[1].split("[.\\-]");
        if ("1".equals(stringArray2[0])) {
            return Integer.parseInt(stringArray2[1]);
        }
        return Integer.parseInt(stringArray2[0]);
    }

    private static String getBurpPath() {
        String string = "burpsuite_jar_not_found.jar";
        try {
            long l = 0L;
            File file = new File(KeygenForm.class.getProtectionDomain().getCodeSource().getLocation().toURI().getPath());
            String string2 = file.isDirectory() ? file.getPath() : file.getParentFile().toString();
            DirectoryStream<Path> directoryStream = Files.newDirectoryStream(Paths.get(string2, new String[0]), "burpsuite_*.jar");
            for (Path path : directoryStream) {
                if (Files.isDirectory(path, new LinkOption[0]) || l >= path.toFile().lastModified()) continue;
                l = path.toFile().lastModified();
                string = path.toString();
            }
            directoryStream.close();
        }
        catch (Throwable throwable) {
            // empty catch block
        }
        return string;
    }

    private static String[] GetCMD() {
        File file = new File(KeygenForm.class.getProtectionDomain().getCodeSource().getLocation().getPath());
        String string = file.getName();
        String string2 = KeygenForm.getJavaPath();
        int n = KeygenForm.getJavaVersion(string2);
        String string3 = KeygenForm.getBurpPath();
        ArrayList<Object> arrayList = new ArrayList<Object>();
        arrayList.add(string2);
        if (n == 0) {
            return new String[]{"Cannot find java! Please put jdk in the same path with keygen."};
        }
        if (n == 16) {
            arrayList.add("--illegal-access=permit");
        }
        if (n >= 17) {
            arrayList.add("--add-opens=java.desktop/javax.swing=ALL-UNNAMED");
            arrayList.add("--add-opens=java.base/java.lang=ALL-UNNAMED");
            arrayList.add("--add-opens=java.base/jdk.internal.org.objectweb.asm=ALL-UNNAMED");
            arrayList.add("--add-opens=java.base/jdk.internal.org.objectweb.asm.tree=ALL-UNNAMED");
            arrayList.add("--add-opens=java.base/jdk.internal.org.objectweb.asm.Opcodes=ALL-UNNAMED");
        }
        if (n > 8) {
            File agentJar = file.isDirectory() ? new File(file, "burploader.jar") : file;
            arrayList.add("-javaagent:" + agentJar.getAbsolutePath());
            arrayList.add("-noverify");
            arrayList.add("-jar");
            arrayList.add(string3);
            if (projectFilePath != null && !projectFilePath.isEmpty()) {
                // PortSwigger docs use --project-file=PATH (skips project wizard)
                arrayList.add("--project-file=" + projectFilePath);
            }
            return arrayList.toArray(new String[0]);
        }
        return new String[]{"Not support Java 8, please use old version!"};
    }

    private static String GetCMDStr(String[] stringArray) {
        StringBuilder stringBuilder = new StringBuilder();
        for (String string : stringArray) {
            stringBuilder.append("\"").append(string).append("\" ");
        }
        return stringBuilder.toString();
    }


    /** Launch Burp with cwd = loader home; print the exact command for debugging. */
    private static void startBurp() throws IOException {
        String[] cmd = KeygenForm.GetCMD();
        System.out.println("[OK] launch: " + KeygenForm.GetCMDStr(cmd));
        new ProcessBuilder(cmd).directory(KeygenForm.getLoaderHomeDir()).start();
    }


    private static boolean verifyFile(File file) {
        if (!file.exists() || file.isDirectory()) {
            return false;
        }
        if (!file.canExecute()) {
            System.out.println("Warning: '" + file.getPath() + "' can not execute!");
            return false;
        }
        System.out.println("\u001b[32mSuccess\u001b[0m: '" + file.getPath() + "' can execute!");
        return true;
    }

    private static String verifyPath(String string) {
        File file = new File(string);
        if (KeygenForm.verifyFile(file)) {
            return file.getPath();
        }
        file = new File(string + ".exe");
        if (KeygenForm.verifyFile(file)) {
            return file.getPath();
        }
        return null;
    }

    private static String getJavaPath() {
        if (cachedJavaPath != null) return cachedJavaPath;
        // Explicit java from the launcher (unix/windows) or user env — full path.
        String envJava = System.getenv("BURP_JAVA");
        if (envJava != null && !envJava.isEmpty()) {
            String check = KeygenForm.verifyPath(envJava);
            if (check != null) return cachedJavaPath = check;
        }
        File file = new File(KeygenForm.class.getProtectionDomain().getCodeSource().getLocation().getPath());
        String loaderDir = file.isDirectory() ? file.getPath() : file.getParent();
        ArrayList<String> candidateDirs = new ArrayList<String>();
        candidateDirs.add(loaderDir + File.separator + "bin");
        candidateDirs.add(loaderDir + File.separator + "jre" + File.separator + "bin");
        candidateDirs.add(loaderDir + File.separator + "jdk" + File.separator + "bin");
        // The JVM running this loader. Try the RAW path first: URLDecoder would
        // turn '+' into a space, breaking installs like
        // ~/.local/share/mise/installs/java/21.0.13+9.0.LTS.
        candidateDirs.add(System.getProperty("java.home") + File.separator + "bin");
        String string = null;
        for (String string2 : candidateDirs) {
            string = KeygenForm.verifyPath(string2 + File.separator + "java");
            if (string != null) return cachedJavaPath = string;
            // Windows / URL-escaped install dirs: decode only when the raw path missed.
            try {
                String decoded = URLDecoder.decode(string2, "utf-8");
                if (!decoded.equals(string2)) {
                    string = KeygenForm.verifyPath(decoded + File.separator + "java");
                    if (string != null) return cachedJavaPath = string;
                }
            }
            catch (Exception exception) {
                // keep scanning
            }
            try {
                DirectoryStream<Path> directoryStream = Files.newDirectoryStream(Paths.get(string2, new String[0]), "java[0-9]{1,2}");
                for (Path path : directoryStream) {
                    if (Files.isDirectory(path, new LinkOption[0]) || !Files.isExecutable(path)) continue;
                    return cachedJavaPath = path.toString();
                }
                directoryStream = Files.newDirectoryStream(Paths.get(string2, new String[0]), "java[0-9]{1,2}\\.exe");
                for (Path path : directoryStream) {
                    if (Files.isDirectory(path, new LinkOption[0]) || !Files.isExecutable(path)) continue;
                    return cachedJavaPath = path.toString();
                }
            }
            catch (IOException iOException) {
                // empty catch block
            }
        }
        return string;
    }

    private static String readProperty(String string) {
        Properties properties = new Properties();
        File file = new File(ConfigFileName);
        try {
            file.createNewFile();
        }
        catch (Exception exception) {
            return "0";
        }
        try {
            InputStream inputStream = Files.newInputStream(file.toPath(), new OpenOption[0]);
            properties.load(inputStream);
        }
        catch (IOException iOException) {
            return "0";
        }
        return properties.getProperty(string);
    }

    private static void setProperty(String string, String string2) {
        Properties properties = new Properties();
        try {
            InputStream inputStream = Files.newInputStream(Paths.get(ConfigFileName, new String[0]), new OpenOption[0]);
            properties.load(inputStream);
            properties.setProperty(string, string2);
            FileOutputStream fileOutputStream = new FileOutputStream(ConfigFileName, false);
            properties.store(fileOutputStream, "");
            fileOutputStream.close();
        }
        catch (IOException iOException) {
            // empty catch block
        }
    }

    public static String GetHTTPBody(String string) {
        try {
            URL uRL = new URL(string);
            HttpsURLConnection httpsURLConnection = (HttpsURLConnection)uRL.openConnection();
            httpsURLConnection.connect();
            if (httpsURLConnection.getResponseCode() == 200) {
                String string2;
                InputStream inputStream = httpsURLConnection.getInputStream();
                BufferedReader bufferedReader = new BufferedReader(new InputStreamReader(inputStream, StandardCharsets.UTF_8));
                StringBuilder stringBuilder = new StringBuilder();
                while ((string2 = bufferedReader.readLine()) != null) {
                    stringBuilder.append(string2);
                    stringBuilder.append("\r\n");
                }
                return stringBuilder.toString();
            }
        }
        catch (Exception exception) {
            // empty catch block
        }
        return "";
    }

    private static void trustAllHosts() {
        TrustManager[] trustManagerArray = new TrustManager[]{new X509TrustManager(){

            @Override
            public X509Certificate[] getAcceptedIssuers() {
                return new X509Certificate[0];
            }

            @Override
            public void checkClientTrusted(X509Certificate[] x509CertificateArray, String string) {
            }

            @Override
            public void checkServerTrusted(X509Certificate[] x509CertificateArray, String string) {
            }
        }};
        try {
            SSLContext sSLContext = SSLContext.getInstance("TLS");
            sSLContext.init(null, trustManagerArray, new SecureRandom());
            HttpsURLConnection.setDefaultSSLSocketFactory(sSLContext.getSocketFactory());
        }
        catch (Exception exception) {
            exception.printStackTrace();
        }
    }

    private static String GetLatestVersion() {
        // PortSwigger JSON schema (2025+): ResultSet.Results[].builds[] with
        // BuildCategoryPlatform=Jar and categories containing Desktop.
        // Old ProductId/ProductPlatform needle no longer exists.
        String body = KeygenForm.GetHTTPBody("https://portswigger.net/burp/releases/data?pageSize=15");
        if (body == null || body.isEmpty()) {
            return "";
        }
        int from = 0;
        while (true) {
            int jarIdx = body.indexOf("\"BuildCategoryPlatform\":\"Jar\"", from);
            if (jarIdx < 0) {
                return "";
            }
            int brace = body.indexOf('}', jarIdx);
            int verKey = body.indexOf("\"Version\":\"", jarIdx);
            if (brace < 0 || verKey < 0 || verKey > brace) {
                from = jarIdx + 1;
                continue;
            }
            verKey += "\"Version\":\"".length();
            int verEnd = body.indexOf('"', verKey);
            if (verEnd < 0) {
                from = jarIdx + 1;
                continue;
            }
            String version = body.substring(verKey, verEnd);
            int nextBuilds = body.indexOf("\"builds\":[", jarIdx + 30);
            int catIdx = body.indexOf("\"categories\":[", jarIdx);
            if (catIdx > 0 && (nextBuilds < 0 || catIdx < nextBuilds)) {
                int catEnd = body.indexOf(']', catIdx);
                if (catEnd > catIdx) {
                    String cats = body.substring(catIdx, catEnd + 1);
                    if (cats.contains("\"Desktop\"")) {
                        return version;
                    }
                }
            }
            from = jarIdx + 1;
        }
    }


    /**
     * Resolve project file from CLI (-p / --project-file) or env
     * (BURPSUITE_PROJECT_FILE, then BURP_PROJECT_FILE). Relative paths are
     * under loader home. Missing file exits non-zero — single check for all platforms.
     */
    private static void configureProjectFile(String[] args) {
        String raw = null;
        if (args != null) {
            int i = 0;
            while (i < args.length) {
                String a = args[i];
                if ("--project-file".equals(a) || "-p".equals(a)) {
                    if (i + 1 >= args.length) {
                        System.err.println("[ERR] --project-file needs a path (e.g. Projects/cepatedge.burp)");
                        System.exit(1);
                    }
                    raw = args[i + 1];
                    i += 2;
                    continue;
                }
                ++i;
            }
        }
        if (raw == null || raw.isEmpty()) {
            raw = System.getenv("BURPSUITE_PROJECT_FILE");
        }
        if (raw == null || raw.isEmpty()) {
            raw = System.getenv("BURP_PROJECT_FILE");
        }
        if (raw == null || raw.isEmpty()) {
            return;
        }
        File f = new File(raw);
        if (!f.isAbsolute()) {
            f = new File(KeygenForm.getLoaderHomeDir(), raw);
        }
        try {
            f = f.getCanonicalFile();
        }
        catch (IOException iOException) {
            f = f.getAbsoluteFile();
        }
        if (!f.isFile()) {
            System.err.println("[ERR] Burp project file not found: " + f.getPath());
            System.exit(1);
        }
        projectFilePath = f.getPath();
        System.out.println("[OK] project-file: " + projectFilePath);
    }

    private static File getLoaderHomeDir() {
        try {
            File file = new File(KeygenForm.class.getProtectionDomain().getCodeSource().getLocation().toURI().getPath());
            return file.isDirectory() ? file : file.getParentFile();
        }
        catch (Exception exception) {
            return new File(".");
        }
    }

    private static void pruneOtherBurpJars(File keep) {
        File dir = keep.getParentFile();
        if (dir == null || !dir.isDirectory()) {
            return;
        }
        File[] files = dir.listFiles((d, name) -> name.startsWith("burpsuite_") && name.endsWith(".jar"));
        if (files == null) {
            return;
        }
        String keepName = keep.getName();
        for (File f : files) {
            if (f.getName().equals(keepName)) {
                continue;
            }
            // never delete the loader itself
            if (f.getName().equals("burploader.jar")) {
                continue;
            }
            //noinspection ResultOfMethodCallIgnored
            f.delete();
        }
    }

    /** Download Pro JAR for version into loader home; prune siblings; refresh loader command. */
    private static boolean downloadAndInstallLatest(String version) {
        if (version == null || version.isEmpty()) {
            return false;
        }
        File home = KeygenForm.getLoaderHomeDir();
        String destName = "burpsuite_pro_v" + version + ".jar";
        File dest = new File(home, destName);
        File tmp = new File(home, destName + ".partial");
        String url = DownloadURL + version;
        try {
            if (tmp.exists()) {
                //noinspection ResultOfMethodCallIgnored
                tmp.delete();
            }
            URL uRL = new URL(url);
            HttpsURLConnection conn = (HttpsURLConnection)uRL.openConnection();
            conn.setInstanceFollowRedirects(true);
            conn.connect();
            int code = conn.getResponseCode();
            // follow one redirect manually if needed
            if (code == 301 || code == 302 || code == 307 || code == 308) {
                String loc = conn.getHeaderField("Location");
                conn.disconnect();
                conn = (HttpsURLConnection)new URL(loc).openConnection();
                conn.connect();
                code = conn.getResponseCode();
            }
            if (code != 200) {
                return false;
            }
            long total = conn.getContentLengthLong();
            try (InputStream in = conn.getInputStream();
                 FileOutputStream out = new FileOutputStream(tmp)) {
                byte[] buf = new byte[1024 * 256];
                long got = 0;
                int n;
                long lastUi = 0;
                while ((n = in.read(buf)) >= 0) {
                    out.write(buf, 0, n);
                    got += n;
                    long now = System.currentTimeMillis();
                    if (now - lastUi > 500) {
                        lastUi = now;
                        final long g = got;
                        final long t = total;
                        SwingUtilities.invokeLater(() -> {
                            if (t > 0) {
                                label0_1.setText(String.format("Downloading %s… %.0f%%", version, 100.0 * g / t));
                            } else {
                                label0_1.setText(String.format("Downloading %s… %d MiB", version, g / (1024 * 1024)));
                            }
                        });
                    }
                }
            }
            if (tmp.length() < 50L * 1024 * 1024) {
                //noinspection ResultOfMethodCallIgnored
                tmp.delete();
                return false;
            }
            Files.move(tmp.toPath(), dest.toPath(), StandardCopyOption.REPLACE_EXISTING);
            KeygenForm.pruneOtherBurpJars(dest);
            SwingUtilities.invokeLater(() -> {
                String[] cmd = KeygenForm.GetCMD();
                text_cmd.setText(KeygenForm.GetCMDStr(cmd));
                btn_run.setEnabled(!text_cmd.getText().contains("burpsuite_jar_not_found.jar"));
                check_autorun.setEnabled(btn_run.isEnabled());
                label0_1.setText("Installed burpsuite_pro_v" + version + ".jar — ready to Run");
                label0_1.setForeground(new Color(0, 100, 0));
            });
            return true;
        }
        catch (Exception exception) {
            exception.printStackTrace();
            //noinspection ResultOfMethodCallIgnored
            tmp.delete();
            return false;
        }
    }

    private static void startDownloadInstallRelaunch(String version, boolean offerRun) {
        label0_1.setText("Downloading Burp " + version + "…");
        label0_1.setForeground(Color.BLUE);
        label0_1.setCursor(Cursor.getDefaultCursor());
        new Thread(() -> {
            boolean ok = KeygenForm.downloadAndInstallLatest(version);
            SwingUtilities.invokeLater(() -> {
                if (!ok) {
                    label0_1.setText("Download failed — check network or drop JAR into Burp home");
                    label0_1.setForeground(Color.RED);
                    KeygenForm.attachDownloadClick(version);
                    return;
                }
                if (offerRun) {
                    int choice = JOptionPane.showConfirmDialog(
                        frame,
                        "Installed Burp " + version + " and removed older burpsuite_*.jar files in this folder.\nLaunch now with the loader?",
                        "Burp updated",
                        JOptionPane.YES_NO_OPTION
                    );
                    if (choice == JOptionPane.YES_OPTION) {
                        try {
                            KeygenForm.startBurp();
                        }
                        catch (IOException iOException) {
                            iOException.printStackTrace();
                        }
                    }
                }
            });
        }, "burp-jar-download").start();
    }

    private static void attachDownloadClick(String version) {
        MouseListener[] old = label0_1.getMouseListeners();
        for (MouseListener a : old) {
            label0_1.removeMouseListener(a);
        }
        label0_1.setCursor(Cursor.getPredefinedCursor(Cursor.HAND_CURSOR));
        label0_1.addMouseListener(new MouseAdapter(){
            @Override
            public void mouseClicked(MouseEvent mouseEvent) {
                int choice = JOptionPane.showConfirmDialog(
                    frame,
                    "Download Burp " + version + " into:\n" + KeygenForm.getLoaderHomeDir()
                        + "\n\nThis replaces older burpsuite_*.jar files in that folder (~hundreds of MiB).",
                    "Install / update Burp",
                    JOptionPane.OK_CANCEL_OPTION
                );
                if (choice == JOptionPane.OK_OPTION) {
                    KeygenForm.startDownloadInstallRelaunch(version, true);
                }
            }
        });
    }

    public static void main(String[] stringArray) {
        try {
            UIManager.setLookAndFeel(UIManager.getSystemLookAndFeelClassName());
            KeygenForm.trustAllHosts();
        }
        catch (Exception exception) {
            // empty catch block
        }
        KeygenForm.configureProjectFile(stringArray);
        if (KeygenForm.readProperty("auto_run") == null) {
            KeygenForm.setProperty("auto_run", "0");
            KeygenForm.setProperty("ignore", "0");
        }
        String[] stringArray2 = KeygenForm.GetCMD();
        String string = KeygenForm.GetCMDStr(stringArray2);
        if (KeygenForm.readProperty("auto_run").equals("1")) {
            try {
                KeygenForm.startBurp();
                if (KeygenForm.readProperty("ignore").equals("1") || string.contains(KeygenForm.GetLatestVersion() + ".jar")) {
                    System.exit(0);
                }
            }
            catch (IOException iOException) {
                iOException.printStackTrace();
            }
        }
        panel1 = new JPanel();
        panel2 = new JPanel();
        panel3 = new JPanel();
        frame = new JFrame("Burp Suite Pro Loader & Keygen | For Educational Use Only");
        btn_run = new JButton("Run");
        label0_1 = new JLabel("Checking the latest version of BurpSuite...");
        JLabel jLabel = new JLabel("Loader Command:", 4);
        JLabel jLabel2 = new JLabel("License Text:", 4);
        text_cmd = new JTextField(string);
        text_license_text = new JTextField();
        text_license_text.setEnabled(false);
        text_license_text.setText("Licensed to Burp");
        text_license = new JTextArea(Keygen.generateLicense(text_license_text.getText()));
        request = new JTextArea();
        response = new JTextArea();
        check_autorun = new JCheckBox("Auto Run");
        check_ignore = new JCheckBox("Ignore Update");
        check_autorun.setBounds(150, 25, 120, 20);
        check_autorun.setSelected(KeygenForm.readProperty("auto_run").equals("1"));
        check_autorun.addChangeListener(changeEvent -> {
            if (check_autorun.isSelected()) {
                KeygenForm.setProperty("auto_run", "1");
            } else {
                KeygenForm.setProperty("auto_run", "0");
            }
        });
        check_ignore.setBounds(270, 25, 160, 20);
        check_ignore.setSelected(KeygenForm.readProperty("ignore").equals("1"));
        check_ignore.addChangeListener(changeEvent -> {
            if (check_ignore.isSelected()) {
                KeygenForm.setProperty("ignore", "1");
            } else {
                KeygenForm.setProperty("ignore", "0");
            }
        });
        label0_1.setLocation(150, 5);
        jLabel.setBounds(5, 50, 140, 22);
        text_cmd.setLocation(150, 50);
        btn_run.setSize(60, 22);
        jLabel2.setBounds(5, 77, 140, 22);
        text_license_text.setLocation(150, 77);
        panel1.setBorder(BorderFactory.createTitledBorder("License"));
        panel2.setBorder(BorderFactory.createTitledBorder("Activation Request"));
        panel3.setBorder(BorderFactory.createTitledBorder("Activation Response"));
        text_license.setLocation(10, 15);
        request.setLocation(10, 15);
        response.setLocation(10, 15);
        panel1.setLayout(null);
        panel2.setLayout(null);
        panel3.setLayout(null);
        frame.setLayout(null);
        frame.setMinimumSize(new Dimension(800, 500));
        frame.setLocationRelativeTo(null);
        frame.setDefaultCloseOperation(3);
        frame.setBackground(Color.LIGHT_GRAY);
        frame.addComponentListener(new ComponentAdapter(){

            @Override
            public void componentResized(ComponentEvent componentEvent) {
                int n = frame.getHeight() - 150;
                int n2 = frame.getWidth();
                text_cmd.setSize(n2 - 235, 22);
                btn_run.setLocation(n2 - 80, 50);
                text_license_text.setSize(n2 - 170, 22);
                label0_1.setSize(n2 - 170, 20);
                text_license.setSize((n2 - 15) / 2 - 25, n / 2 - 25);
                request.setSize((n2 - 15) / 2 - 25, n / 2 - 25);
                response.setSize(n2 - 43, n / 2 - 25);
                panel1.setBounds(5, 104, (n2 - 15) / 2 - 5, n / 2);
                panel2.setBounds(3 + (n2 - 15) / 2, 104, (n2 - 15) / 2 - 5, n / 2);
                panel3.setBounds(5, 109 + n / 2, n2 - 23, n / 2);
            }
        });
        btn_run.addMouseListener(new MouseAdapter(){

            @Override
            public void mouseClicked(MouseEvent mouseEvent) {
                super.mouseClicked(mouseEvent);
                try {
                    KeygenForm.startBurp();
                }
                catch (IOException iOException) {
                    iOException.printStackTrace();
                }
            }
        });
        text_license.setLineWrap(true);
        text_license.setEditable(false);
        text_license_text.setHorizontalAlignment(0);
        text_license.setBorder(BorderFactory.createLineBorder(Color.LIGHT_GRAY, 1));
        text_license_text.getDocument().addDocumentListener(new DocumentListener(){

            @Override
            public void insertUpdate(DocumentEvent documentEvent) {
                text_license.setText(Keygen.generateLicense(text_license_text.getText()));
            }

            @Override
            public void removeUpdate(DocumentEvent documentEvent) {
                text_license.setText(Keygen.generateLicense(text_license_text.getText()));
            }

            @Override
            public void changedUpdate(DocumentEvent documentEvent) {
                text_license.setText(Keygen.generateLicense(text_license_text.getText()));
            }
        });
        request.setLineWrap(true);
        request.setBorder(BorderFactory.createLineBorder(Color.LIGHT_GRAY, 1));
        request.getDocument().addDocumentListener(new DocumentListener(){

            @Override
            public void insertUpdate(DocumentEvent documentEvent) {
                response.setText(Keygen.generateActivation(request.getText()));
            }

            @Override
            public void removeUpdate(DocumentEvent documentEvent) {
                response.setText(Keygen.generateActivation(request.getText()));
            }

            @Override
            public void changedUpdate(DocumentEvent documentEvent) {
                response.setText(Keygen.generateActivation(request.getText()));
            }
        });
        response.setLineWrap(true);
        response.setBorder(BorderFactory.createLineBorder(Color.LIGHT_GRAY, 1));
        frame.add(check_autorun);
        frame.add(check_ignore);
        frame.add(btn_run);
        frame.add(label0_1);
        frame.add(jLabel);
        frame.add(jLabel2);
        frame.add(panel1);
        frame.add(panel2);
        frame.add(panel3);
        frame.add(text_cmd);
        frame.add(text_license_text);
        panel1.add(text_license);
        panel2.add(request);
        panel3.add(response);
        if (text_cmd.getText().contains("burpsuite_jar_not_found.jar")) {
            btn_run.setEnabled(false);
            check_autorun.setSelected(false);
            check_autorun.setEnabled(false);
        }
        frame.setVisible(true);
        btn_run.setFocusable(false);
        LatestVersion = KeygenForm.GetLatestVersion();
        boolean jarMissing = text_cmd.getText().contains("burpsuite_jar_not_found.jar");
        if (LatestVersion.equals("")) {
            label0_1.setText("Failed to check the latest version of BurpSuite");
            label0_1.setForeground(Color.RED);
            if (jarMissing) {
                label0_1.setText("Burp jar missing — run: ./scripts/setup/burp/main.sh --fetch-jar -y");
            }
        } else if (jarMissing) {
            label0_1.setText("Burp jar missing. Click to download latest (" + LatestVersion + ").");
            label0_1.setForeground(Color.BLUE);
            KeygenForm.attachDownloadClick(LatestVersion);
        } else if (!string.contains(LatestVersion + ".jar") && !string.contains("v" + LatestVersion + ".jar")) {
            // local names: burpsuite_pro_v2026.7.2.jar or …2026.7.2.jar
            label0_1.setText("Latest version: " + LatestVersion + ". Click to download & replace.");
            label0_1.setForeground(Color.BLUE);
            KeygenForm.attachDownloadClick(LatestVersion);
        } else {
            label0_1.setText("Your BurpSuite is already the latest version (" + LatestVersion + ")");
            label0_1.setForeground(new Color(0, 100, 0));
        }
    }
}

