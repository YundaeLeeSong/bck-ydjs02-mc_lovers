package minecraft.wrapper;

import com.sun.net.httpserver.HttpServer;
import org.junit.Test;

import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;
import java.util.Properties;
import java.util.stream.Stream;

import static org.junit.Assert.*;

/**
 * Unit and local-HTTP tests for dynamic Hangar {@code latestrelease} version
 * resolution in {@link DownloadConfig}, {@link HttpDownloader}, and
 * {@link ResourceProvisioner}, including post-injection stale-jar cleanup.
 */
public class ResourceProvisionerTest {

    @Test
    public void testBundledDownloadPropertiesLoadsDynamicHangarEntries() throws ProvisioningException {
        DownloadConfig cfg = DownloadConfig.load("download.properties");

        assertNull("Geyser uses a direct floating URL", cfg.pluginVersionUrl(PluginId.GEYSER));
        assertNull("Floodgate uses a direct floating URL", cfg.pluginVersionUrl(PluginId.FLOODGATE));

        assertEquals(
                "https://hangar.papermc.io/api/v1/projects/ViaVersion/latestrelease",
                cfg.pluginVersionUrl(PluginId.VIAVERSION));
        assertTrue(cfg.pluginUrl(PluginId.VIAVERSION).contains(DownloadConfig.VERSION_PLACEHOLDER));

        assertEquals(
                "https://hangar.papermc.io/api/v1/projects/ViaBackwards/latestrelease",
                cfg.pluginVersionUrl(PluginId.VIABACKWARDS));
        assertTrue(cfg.pluginUrl(PluginId.VIABACKWARDS).contains(DownloadConfig.VERSION_PLACEHOLDER));
    }

    @Test
    public void testDownloadConfigRejectsPlaceholderWithoutVersionUrl() {
        Properties props = baseProperties("http://127.0.0.1:1");
        props.remove("plugin.viaversion.version.url");

        try {
            DownloadConfig.fromProperties(props);
            fail("Expected ProvisioningException when {version} lacks companion version.url");
        } catch (ProvisioningException e) {
            assertTrue(e.getMessage().contains("plugin.viaversion.version.url"));
        }
    }

    @Test
    public void testDownloadConfigRejectsVersionUrlWithoutPlaceholder() {
        Properties props = baseProperties("http://127.0.0.1:1");
        props.setProperty("plugin.viaversion.url", "http://127.0.0.1:1/static/ViaVersion.jar");

        try {
            DownloadConfig.fromProperties(props);
            fail("Expected ProvisioningException when version.url is set without {version}");
        } catch (ProvisioningException e) {
            assertTrue(e.getMessage().contains("plugin.viaversion.url"));
        }
    }

    @Test
    public void testDynamicVersionResolutionAndStaleJarCleanupOverLocalHttp() throws Exception {
        HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        int port = server.getAddress().getPort();
        String baseUrl = "http://127.0.0.1:" + port;

        server.createContext("/projects/ViaVersion/latestrelease",
                exchange -> sendText(exchange, 200, "5.12.3\n"));
        server.createContext("/projects/ViaBackwards/latestrelease",
                exchange -> sendText(exchange, 200, "5.12.3"));
        server.createContext("/projects/ViaVersion/versions/5.12.3/PAPER/download",
                exchange -> sendRedirect(exchange, baseUrl + "/cdn/ViaVersion-5.12.3.jar"));
        server.createContext("/projects/ViaBackwards/versions/5.12.3/PAPER/download",
                exchange -> sendRedirect(exchange, baseUrl + "/cdn/ViaBackwards-5.12.3.jar"));
        server.createContext("/cdn/ViaVersion-5.12.3.jar",
                exchange -> sendBytes(exchange, "vv-5.12.3-jar"));
        server.createContext("/cdn/ViaBackwards-5.12.3.jar",
                exchange -> sendBytes(exchange, "vb-5.12.3-jar"));
        server.createContext("/purpur",
                exchange -> sendRedirect(exchange, baseUrl + "/cdn/purpur-1.21.4-2416.jar"));
        server.createContext("/cdn/purpur-1.21.4-2416.jar",
                exchange -> sendBytes(exchange, "purpur-2416-jar"));
        server.createContext("/geyser",
                exchange -> sendRedirect(exchange, baseUrl + "/cdn/Geyser-Spigot.jar"));
        server.createContext("/cdn/Geyser-Spigot.jar",
                exchange -> sendBytes(exchange, "geyser-jar"));
        server.createContext("/floodgate",
                exchange -> sendRedirect(exchange, baseUrl + "/cdn/floodgate-spigot.jar"));
        server.createContext("/cdn/floodgate-spigot.jar",
                exchange -> sendBytes(exchange, "floodgate-jar"));
        server.start();

        Path tempHome = Files.createTempDirectory("mclovers_home_test");
        String originalHome = System.getProperty("user.home");
        try {
            System.setProperty("user.home", tempHome.toString());

            Path baseDir = tempHome.resolve("mclovers-server");
            Path pluginsDir = baseDir.resolve("plugins");
            Path vvConfigDir = pluginsDir.resolve("ViaVersion");
            Files.createDirectories(vvConfigDir);

            // Seed older jars and unrelated files to verify selective stale cleanup.
            Path oldServer = baseDir.resolve("purpur-1.21.4-2400.jar");
            Path oldVv = pluginsDir.resolve("ViaVersion-5.11.0.jar");
            Path oldVb = pluginsDir.resolve("ViaBackwards-5.11.0.jar");
            Path unrelatedPlugin = pluginsDir.resolve("custom-plugin.jar");
            Path vvConfigFile = vvConfigDir.resolve("config.yml");
            Files.writeString(oldServer, "old-server");
            Files.writeString(oldVv, "old-vv");
            Files.writeString(oldVb, "old-vb");
            Files.writeString(unrelatedPlugin, "keep-me");
            Files.writeString(vvConfigFile, "keep-config: true");

            DownloadConfig cfg = DownloadConfig.fromProperties(baseProperties(baseUrl));
            ResourceProvisioner provisioner =
                    new ResourceProvisioner(baseDir, cfg, new HttpDownloader());

            String serverJar = provisioner.provision();

            assertEquals("purpur-1.21.4-2416.jar", serverJar);
            assertTrue(Files.exists(baseDir.resolve("purpur-1.21.4-2416.jar")));
            assertTrue(Files.exists(pluginsDir.resolve("Geyser-Spigot.jar")));
            assertTrue(Files.exists(pluginsDir.resolve("floodgate-spigot.jar")));
            assertTrue(Files.exists(pluginsDir.resolve("ViaVersion-5.12.3.jar")));
            assertTrue(Files.exists(pluginsDir.resolve("ViaBackwards-5.12.3.jar")));

            assertFalse("Superseded server jar must be removed", Files.exists(oldServer));
            assertFalse("Superseded ViaVersion jar must be removed", Files.exists(oldVv));
            assertFalse("Superseded ViaBackwards jar must be removed", Files.exists(oldVb));
            assertTrue("Unrelated plugin jar must remain intact", Files.exists(unrelatedPlugin));
            assertTrue("Plugin config subdirectory must remain intact", Files.exists(vvConfigFile));
        } finally {
            System.setProperty("user.home", originalHome);
            server.stop(0);
            deleteRecursive(tempHome);
        }
    }

    @Test
    public void testInvalidResolvedVersionTokenAbortsWithoutTouchingExistingPlugins() throws Exception {
        Path tempHome = Files.createTempDirectory("mclovers_invalid_ver_test");
        String originalHome = System.getProperty("user.home");
        try {
            System.setProperty("user.home", tempHome.toString());

            Path baseDir = tempHome.resolve("mclovers-server");
            Path pluginsDir = baseDir.resolve("plugins");
            Files.createDirectories(pluginsDir);
            Path existingVv = pluginsDir.resolve("ViaVersion-5.11.0.jar");
            Files.writeString(existingVv, "existing-vv");

            DownloadConfig cfg = DownloadConfig.fromProperties(baseProperties("http://127.0.0.1:1"));
            Downloader fakeDownloader = new Downloader() {
                @Override
                public Path download(String url, Path stagingDir) throws ProvisioningException {
                    try {
                        String name = url.endsWith("/purpur") ? "purpur-1.21.4-2416.jar"
                                : url.endsWith("/geyser") ? "Geyser-Spigot.jar"
                                : "floodgate-spigot.jar";
                        Path file = stagingDir.resolve(name);
                        Files.writeString(file, "stub");
                        return file;
                    } catch (IOException e) {
                        throw new ProvisioningException("stub error", null, e);
                    }
                }

                @Override
                public String fetchText(String url) {
                    return "../<html>bad</html>";
                }
            };

            ResourceProvisioner provisioner = new ResourceProvisioner(baseDir, cfg, fakeDownloader);
            try {
                provisioner.provision();
                fail("Expected ProvisioningException for invalid version token");
            } catch (ProvisioningException e) {
                assertTrue(e.getMessage().contains("invalid version token"));
            }
            assertTrue("Existing plugin must remain untouched on failure", Files.exists(existingVv));
        } finally {
            System.setProperty("user.home", originalHome);
            deleteRecursive(tempHome);
        }
    }

    private static Properties baseProperties(String baseUrl) {
        Properties props = new Properties();
        props.setProperty("base.dir.name", "mclovers-server");
        props.setProperty("staging.dir.name", "mclovers-resources");
        props.setProperty("server.url", baseUrl + "/purpur");
        props.setProperty("server.pattern", "^purpur-.*\\.jar$");
        props.setProperty("plugin.geyser.url", baseUrl + "/geyser");
        props.setProperty("plugin.geyser.pattern", "^Geyser-Spigot.*\\.jar$");
        props.setProperty("plugin.floodgate.url", baseUrl + "/floodgate");
        props.setProperty("plugin.floodgate.pattern", "^floodgate-spigot.*\\.jar$");
        props.setProperty("plugin.viaversion.version.url",
                baseUrl + "/projects/ViaVersion/latestrelease");
        props.setProperty("plugin.viaversion.url",
                baseUrl + "/projects/ViaVersion/versions/{version}/PAPER/download");
        props.setProperty("plugin.viaversion.pattern", "^ViaVersion.*\\.jar$");
        props.setProperty("plugin.viabackwards.version.url",
                baseUrl + "/projects/ViaBackwards/latestrelease");
        props.setProperty("plugin.viabackwards.url",
                baseUrl + "/projects/ViaBackwards/versions/{version}/PAPER/download");
        props.setProperty("plugin.viabackwards.pattern", "^ViaBackwards.*\\.jar$");
        return props;
    }

    private static void sendText(com.sun.net.httpserver.HttpExchange exchange, int status, String body)
            throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = exchange.getResponseBody()) {
            os.write(bytes);
        }
    }

    private static void sendBytes(com.sun.net.httpserver.HttpExchange exchange, String content)
            throws IOException {
        byte[] bytes = content.getBytes(StandardCharsets.UTF_8);
        exchange.sendResponseHeaders(200, bytes.length);
        try (OutputStream os = exchange.getResponseBody()) {
            os.write(bytes);
        }
    }

    private static void sendRedirect(com.sun.net.httpserver.HttpExchange exchange, String location)
            throws IOException {
        exchange.getResponseHeaders().add("Location", location);
        exchange.sendResponseHeaders(301, -1);
        exchange.close();
    }

    private static void deleteRecursive(Path root) throws IOException {
        if (!Files.exists(root)) {
            return;
        }
        try (Stream<Path> walk = Files.walk(root)) {
            for (Path p : walk.sorted(Comparator.reverseOrder()).toList()) {
                Files.deleteIfExists(p);
            }
        }
    }
}
