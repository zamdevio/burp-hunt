package com.burp.loader.patch;

import jdk.internal.org.objectweb.asm.ClassReader;
import jdk.internal.org.objectweb.asm.ClassVisitor;
import jdk.internal.org.objectweb.asm.ClassWriter;
import jdk.internal.org.objectweb.asm.tree.AbstractInsnNode;
import jdk.internal.org.objectweb.asm.tree.ClassNode;
import jdk.internal.org.objectweb.asm.tree.InsnList;
import jdk.internal.org.objectweb.asm.tree.IntInsnNode;
import jdk.internal.org.objectweb.asm.tree.JumpInsnNode;
import jdk.internal.org.objectweb.asm.tree.LabelNode;
import jdk.internal.org.objectweb.asm.tree.MethodInsnNode;
import jdk.internal.org.objectweb.asm.tree.MethodNode;
import jdk.internal.org.objectweb.asm.tree.VarInsnNode;

public final class BountyPatch implements Patch {
    private static final String FILTER = "com/burp/loader/Filter";

    @Override
    public byte[] apply(String className, byte[] classBytes) {
        if (!"feign/okhttp/OkHttpClient".equals(className)) {
            return null;
        }
        ClassReader classReader = new ClassReader(classBytes);
        ClassNode classNode = new ClassNode();
        classReader.accept(classNode, 0);
        for (MethodNode methodNode : classNode.methods) {
            if (!"toFeignResponse".equals(methodNode.name)
                    || !"(Lokhttp3/Response;Lfeign/Request;)Lfeign/Response;".equals(methodNode.desc)) {
                continue;
            }
            InsnList instructions = methodNode.instructions;
            for (AbstractInsnNode node : instructions.toArray()) {
                if (!(node instanceof MethodInsnNode) || node.getOpcode() != 182) {
                    continue;
                }
                MethodInsnNode methodInsn = (MethodInsnNode) node;
                if (!"feign/Response$Builder".equals(methodInsn.owner)
                        || !"build".equals(methodInsn.name)
                        || !"()Lfeign/Response;".equals(methodInsn.desc)) {
                    continue;
                }
                InsnList inject = new InsnList();
                inject.add(new VarInsnNode(25, 1));
                inject.add(new MethodInsnNode(182, "feign/Request", "url", "()Ljava/lang/String;", false));
                inject.add(new VarInsnNode(25, 1));
                inject.add(new MethodInsnNode(182, "feign/Request", "body", "()[B", false));
                inject.add(new MethodInsnNode(184, FILTER, "BountyFilter", "(Ljava/lang/String;[B)[B", false));
                inject.add(new VarInsnNode(58, 2));
                inject.add(new VarInsnNode(25, 2));
                LabelNode skip = new LabelNode();
                inject.add(new JumpInsnNode(198, skip));
                inject.add(new VarInsnNode(25, 2));
                inject.add(new MethodInsnNode(182, "feign/Response$Builder", "body", "([B)Lfeign/Response$Builder;", false));
                inject.add(new IntInsnNode(17, 200));
                inject.add(new MethodInsnNode(182, "feign/Response$Builder", "status", "(I)Lfeign/Response$Builder;", false));
                inject.add(skip);
                instructions.insertBefore(methodInsn, inject);
            }
        }
        ClassWriter classWriter = new ClassWriter(3);
        classNode.accept((ClassVisitor) classWriter);
        return classWriter.toByteArray();
    }
}
