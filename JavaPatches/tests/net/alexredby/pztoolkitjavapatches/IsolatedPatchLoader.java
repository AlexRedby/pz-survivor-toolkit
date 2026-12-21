package net.alexredby.pztoolkitjavapatches;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;

/** Isolate patch state and substitute one resource for hashing without replacing a game class. */
final class IsolatedPatchLoader extends ClassLoader {
    private static final String PACKAGE = IsolatedPatchLoader.class.getPackageName() + ".";
    private final String incompatible;
    private final boolean missing;
    private String lastResource;

    String lastResource() {
        return lastResource;
    }

    IsolatedPatchLoader(String incompatible, boolean missing) {
        super(IsolatedPatchLoader.class.getClassLoader());
        this.incompatible = incompatible;
        this.missing = missing;
    }

    Class<?> patch(String simpleName) throws ClassNotFoundException {
        return Class.forName(PACKAGE + simpleName, true, this);
    }

    @Override
    protected Class<?> loadClass(String name, boolean resolve) throws ClassNotFoundException {
        if (!name.startsWith(PACKAGE)) return super.loadClass(name, resolve);
        synchronized (getClassLoadingLock(name)) {
            Class<?> type = findLoadedClass(name);
            if (type == null) {
                String resource = name.replace('.', '/') + ".class";
                try (InputStream stream = getParent().getResourceAsStream(resource)) {
                    if (stream == null) throw new ClassNotFoundException(name);
                    byte[] bytes = stream.readAllBytes();
                    type = defineClass(name, bytes, 0, bytes.length);
                } catch (IOException error) {
                    throw new ClassNotFoundException(name, error);
                }
            }
            if (resolve) resolveClass(type);
            return type;
        }
    }

    @Override
    public InputStream getResourceAsStream(String resource) {
        if (resource.endsWith(".class")) lastResource = resource;
        if (!resource.equals(incompatible)) return super.getResourceAsStream(resource);
        if (missing) return null;
        try (InputStream stream = getParent().getResourceAsStream(resource)) {
            if (stream == null) throw new AssertionError("missing native fixture: " + resource);
            byte[] bytes = stream.readAllBytes();
            bytes[0] ^= 1;
            return new ByteArrayInputStream(bytes);
        } catch (IOException error) {
            throw new AssertionError(resource, error);
        }
    }
}
