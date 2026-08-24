package com.burp.loader.patch;

import jdk.internal.org.objectweb.asm.ClassReader;
import jdk.internal.org.objectweb.asm.ClassWriter;
import jdk.internal.org.objectweb.asm.tree.ClassNode;
import jdk.internal.org.objectweb.asm.tree.InsnList;
import jdk.internal.org.objectweb.asm.tree.InsnNode;
import jdk.internal.org.objectweb.asm.tree.JumpInsnNode;
import jdk.internal.org.objectweb.asm.tree.MethodInsnNode;
import jdk.internal.org.objectweb.asm.tree.MethodNode;
import jdk.internal.org.objectweb.asm.tree.TypeInsnNode;
import jdk.internal.org.objectweb.asm.tree.VarInsnNode;

public final class BurpPatch implements Patch {
    private static final String FILTER = "com/burp/loader/Filter";

    @Override
    public byte[] apply(String className, byte[] classBytes) {
        byte[] patched = patchReplace(className, classBytes);
        if (patched != null) {
            return patched;
        }
        return patchExceptionJumps(className, classBytes);
    }

    /** Large burp class: replace license check body with Filter.BurpFilter. */
    private byte[] patchReplace(String className, byte[] classBytes) {
        if (!className.startsWith("burp/") || classBytes.length <= 110000) {
            return null;
        }
        ClassReader classReader = new ClassReader(classBytes);
        ClassNode classNode = new ClassNode();
        classReader.accept(classNode, 0);
        for (MethodNode methodNode : classNode.methods) {
            if (!methodNode.desc.equals("([Ljava/lang/Object;Ljava/lang/Object;)V")
                    || methodNode.instructions.size() <= 20000) {
                continue;
            }
            InsnList insnList = methodNode.instructions;
            insnList.clear();
            insnList.add(new VarInsnNode(25, 0));
            insnList.add(new MethodInsnNode(184, FILTER, "BurpFilter", "([Ljava/lang/Object;)V", false));
            insnList.add(new InsnNode(177));
            methodNode.exceptions.clear();
            methodNode.tryCatchBlocks.clear();
        }
        ClassWriter classWriter = new ClassWriter(3);
        classNode.accept(classWriter);
        return classWriter.toByteArray();
    }

    /** Smaller burp class: force jumps past Exception allocation sites. */
    private byte[] patchExceptionJumps(String className, byte[] classBytes) {
        if (!className.startsWith("burp/") || classBytes.length >= 110000) {
            return null;
        }
        ClassReader classReader = new ClassReader(classBytes);
        ClassNode classNode = new ClassNode();
        classReader.accept(classNode, 0);
        for (MethodNode methodNode : classNode.methods) {
            if (!methodNode.desc.equals("([Ljava/lang/Object;Ljava/lang/Object;)V")
                    || methodNode.instructions.size() <= 20000) {
                continue;
            }
            InsnList insnList = methodNode.instructions;
            int exceptionNews = 0;
            for (int i = insnList.size() - 1; i > 0; --i) {
                if (!(insnList.get(i) instanceof TypeInsnNode)) {
                    continue;
                }
                TypeInsnNode typeInsnNode = (TypeInsnNode) insnList.get(i);
                if (typeInsnNode.getOpcode() != 187 || !"java/lang/Exception".equals(typeInsnNode.desc)) {
                    continue;
                }
                if (++exceptionNews != 2) {
                    continue;
                }
                for (int j = 0; j < 6; ++j) {
                    if (!(insnList.get(i - j) instanceof JumpInsnNode)) {
                        continue;
                    }
                    JumpInsnNode jumpInsnNode = (JumpInsnNode) insnList.get(i - j);
                    methodNode.instructions.insert(insnList.get(i - j), new JumpInsnNode(167, jumpInsnNode.label));
                }
            }
        }
        ClassWriter classWriter = new ClassWriter(3);
        classNode.accept(classWriter);
        return classWriter.toByteArray();
    }
}
