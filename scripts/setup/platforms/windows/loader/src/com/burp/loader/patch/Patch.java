package com.burp.loader.patch;

/**
 * Class-file transform. Return patched bytes, or null to skip.
 */
public interface Patch {
    byte[] apply(String className, byte[] classBytes);
}
