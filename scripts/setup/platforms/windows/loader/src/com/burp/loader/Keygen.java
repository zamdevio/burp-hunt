/*
 * Decompiled with CFR 0.152.
 */
package com.burp.loader;

import java.io.ByteArrayOutputStream;
import java.math.BigInteger;
import java.security.KeyFactory;
import java.security.NoSuchAlgorithmException;
import java.security.Signature;
import java.security.interfaces.RSAPrivateKey;
import java.security.spec.InvalidKeySpecException;
import java.security.spec.PKCS8EncodedKeySpec;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Random;
import javax.crypto.Cipher;
import javax.crypto.spec.SecretKeySpec;

public class Keygen {
    private static final String privateKey2048 = "30820238020100300D06092A864886F70D0101010500048202223082021E02010002820101009D9DF9EB49890DE8F193C89598584BC947BA83727B2D89AA8BE3A4689130FE2E948967D40B656762F9989E59C9655E28E33FD4B4A544126FDD90A566BB61C2D7C74A6829265767B56E28FD2214D4BEB3B1DA4722BC394E2E6AFA0F1689FA9DB442643DDDA84997C5AD15B57EE5BD1A357CABF6ED4CAAA5FB8872E07C8F5FAE1C573C1214DD273C6D8887D7E993208D75118CC2305D60AA337B0999B69988322A8FAA9FBFF49AB70B71723E1CBD79D12640AF19E6FBC28C05E6630414DBAD9AEF912D0AC53E40B7F48EE29BFE1DEFCFB0BDB1B6C5BF8B06DCCA15FA1FC3F468952D481070C92C386D3CE6187B062038A6CA822D352ECEBEAC195918F9BB5C3AC3020100028201005DAD71C754BA3F692E835E1903259F4D6EF33C82C3110A9C316E47DDDA455B1D062D306787AA6A2B1A1B8A29E517F941A5E6DF1DCA87CDC96CCF366EFB799C1B31185915F3F2C8F1BD1A61706B1F1284AC7506087004432235748F991EC2B40E59D3482DC08294D0E9115900A5BCA1A21E89FA45896677262B2FD39A54805273162D655F1AB4392CE4E01A4DD63F7EF387B79D53B73BBE45EA7D9BE64A627CFB3DAE2843E85ED3697672BD4832F5EEB4C18C4D15FEB550E0B5A7018A3CD39A9FD4BDA35A6F88BD00CCBC787419AD57C54FA823EC3D7662710B03C2622E9E2DE546B21CA1C76672B1CC6BD92871A0F96051E31CB060E0DDB4022BEB2897A88761020100020100020100020100020100";
    private static final String privateKey1024 = "30820136020100300D06092A864886F70D0101010500048201203082011C020100028181008D187233EB87AB60DB5BAE8453A7DE035428EB177EC8C60341CAB4CF487052751CA8AFF226EA3E98F0CEEF8AAE12E3716B8A20A24BDE20703865C9DBD9543F92EA6495763DFD6F7507B8607F2A14F52694BB9793FE12D3D9C5D1C0045262EA5E7FA782ED42568C6B7E31019FFFABAEFB79D327A4A7ACBD4D547ACB2DC9CD04030201000281807172A188DBAD977FE680BE3EC9E0E4E33A4D385208F0383EB02CE3DAF33CD520332DF362BA2588B58292710AC9D2882C4F329DF0C11DD66944FF9B21F98A031ED27C19FE2BCF8A09AD3E254A0FD7AB89E0D1E756BCF37ED24D42D1977EA7C1C78ABF4D13F752AE48B426A2DC98C5D13B2313609FAA6441E835DC61D17A01D1A9020100020100020100020100020100";
    private static final byte[] encryption_key = "burpr0x!".getBytes();

    public static String generateActivation(String string) {
        ArrayList<String> arrayList = Keygen.decodeActivationRequest(string);
        if (arrayList == null) {
            return "Error decoding activation request :-(";
        }
        ArrayList<String> arrayList2 = new ArrayList<String>();
        arrayList2.add("0.4315672535134567");
        arrayList2.add(arrayList.get(0));
        arrayList2.add("activation");
        arrayList2.add(arrayList.get(1));
        arrayList2.add("True");
        arrayList2.add("");
        arrayList2.add(arrayList.get(2));
        arrayList2.add(arrayList.get(3));
        arrayList2.add(Keygen.getSign(privateKey2048, Keygen.getSignatureBytes(arrayList2), "SHA256withRSA"));
        arrayList2.add(Keygen.getSign(privateKey1024, Keygen.getSignatureBytes(arrayList2), "SHA1withRSA"));
        return Keygen.prepareArray(arrayList2);
    }

    private static byte[] getSignatureBytes(List<String> list) {
        try {
            ByteArrayOutputStream byteArrayOutputStream = new ByteArrayOutputStream();
            for (String string : list) {
                byteArrayOutputStream.write(string.getBytes());
                byteArrayOutputStream.write(0);
            }
            return byteArrayOutputStream.toByteArray();
        }
        catch (Exception exception) {
            exception.printStackTrace();
            throw new RuntimeException(exception);
        }
    }

    private static String getSign(String string, byte[] byArray, String string2) {
        try {
            Signature signature = Signature.getInstance(string2);
            signature.initSign(Keygen.getPriKeyByHex(string));
            signature.update(byArray);
            byte[] byArray2 = signature.sign();
            return Base64.getEncoder().encodeToString(byArray2);
        }
        catch (Exception exception) {
            exception.printStackTrace();
            return null;
        }
    }

    public static RSAPrivateKey getPriKeyByHex(String string) {
        BigInteger bigInteger = new BigInteger(string, 16);
        byte[] byArray = bigInteger.toByteArray();
        return Keygen.getPriKeyByBytes(byArray);
    }

    public static RSAPrivateKey getPriKeyByBytes(byte[] byArray) {
        try {
            KeyFactory keyFactory = KeyFactory.getInstance("RSA");
            PKCS8EncodedKeySpec pKCS8EncodedKeySpec = new PKCS8EncodedKeySpec(byArray);
            return (RSAPrivateKey)keyFactory.generatePrivate(pKCS8EncodedKeySpec);
        }
        catch (NoSuchAlgorithmException | InvalidKeySpecException generalSecurityException) {
            generalSecurityException.printStackTrace();
            return null;
        }
    }

    public static String generateLicense(String string) {
        ArrayList<String> arrayList = new ArrayList<String>();
        arrayList.add(Keygen.getRandomString());
        arrayList.add("license");
        arrayList.add(string);
        arrayList.add("4102415999000");
        arrayList.add("1");
        arrayList.add("full");
        arrayList.add(Keygen.getSign(privateKey2048, Keygen.getSignatureBytes(arrayList), "SHA256withRSA"));
        arrayList.add(Keygen.getSign(privateKey1024, Keygen.getSignatureBytes(arrayList), "SHA1withRSA"));
        return Keygen.prepareArray(arrayList);
    }

    private static String getRandomString() {
        String string = "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890";
        StringBuilder stringBuilder = new StringBuilder();
        Random random = new Random();
        while (stringBuilder.length() < 32) {
            int n = (int)(random.nextFloat() * (float)string.length());
            stringBuilder.append(string.charAt(n));
        }
        return stringBuilder.toString();
    }

    private static String prepareArray(ArrayList<String> arrayList) {
        try {
            ByteArrayOutputStream byteArrayOutputStream = new ByteArrayOutputStream();
            for (int i = 0; i < arrayList.size() - 1; ++i) {
                byteArrayOutputStream.write(arrayList.get(i).getBytes());
                byteArrayOutputStream.write(0);
            }
            byteArrayOutputStream.write(arrayList.get(arrayList.size() - 1).getBytes());
            return new String(Base64.getEncoder().encode(Keygen.encrypt(byteArrayOutputStream.toByteArray())));
        }
        catch (Exception exception) {
            exception.printStackTrace();
            throw new RuntimeException(exception);
        }
    }

    private static byte[] encrypt(byte[] byArray) {
        try {
            SecretKeySpec secretKeySpec = new SecretKeySpec(encryption_key, "DES");
            Cipher cipher = Cipher.getInstance("DES");
            cipher.init(1, secretKeySpec);
            return cipher.doFinal(byArray);
        }
        catch (Exception exception) {
            exception.printStackTrace();
            throw new RuntimeException(exception);
        }
    }

    private static ArrayList<String> decodeActivationRequest(String string) {
        try {
            ArrayList<String> arrayList = Keygen.getParamsList(string);
            if (arrayList.size() != 5) {
                System.out.print("Activation Request Decoded to wrong size! The following was Decoded: \n");
                System.out.print(arrayList);
                return null;
            }
            return arrayList;
        }
        catch (Exception exception) {
            exception.printStackTrace();
            return null;
        }
    }

    private static ArrayList<String> getParamsList(String string) {
        byte[] byArray = Keygen.decrypt(Base64.getDecoder().decode(string));
        ArrayList<String> arrayList = new ArrayList<String>();
        int n = 0;
        for (int i = 0; i < byArray.length; ++i) {
            if (byArray[i] != 0) continue;
            arrayList.add(new String(byArray, n, i - n));
            n = i + 1;
        }
        arrayList.add(new String(byArray, n, byArray.length - n));
        return arrayList;
    }

    private static byte[] decrypt(byte[] byArray) {
        try {
            SecretKeySpec secretKeySpec = new SecretKeySpec(encryption_key, "DES");
            Cipher cipher = Cipher.getInstance("DES");
            cipher.init(2, secretKeySpec);
            return cipher.doFinal(byArray);
        }
        catch (Exception exception) {
            exception.printStackTrace();
            throw new RuntimeException(exception);
        }
    }
}

