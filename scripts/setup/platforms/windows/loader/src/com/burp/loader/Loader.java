package com.burp.loader;

import com.burp.loader.patch.BigIntegerPatch;
import com.burp.loader.patch.BountyPatch;
import com.burp.loader.patch.BurpPatch;
import com.burp.loader.patch.Patch;
import java.lang.instrument.ClassFileTransformer;
import java.lang.instrument.Instrumentation;
import java.security.ProtectionDomain;

public class Loader implements ClassFileTransformer {
    private final Patch[] patches = {
            new BigIntegerPatch(),
            new BountyPatch(),
            new BurpPatch(),
    };

    public Loader() {
        System.out.println("Burp Loader | For Educational Use Only");
    }

    @Override
    public byte[] transform(
            ClassLoader classLoader,
            String className,
            Class<?> classBeingRedefined,
            ProtectionDomain protectionDomain,
            byte[] classfileBuffer) {
        if (className == null || classfileBuffer == null) {
            return null;
        }
        for (Patch patch : patches) {
            byte[] patched = patch.apply(className, classfileBuffer);
            if (patched != null) {
                return patched;
            }
        }
        return null;
    }

    public static void premain(String agentArgs, Instrumentation instrumentation) {
        instrumentation.addTransformer(new Loader());
    }
}
