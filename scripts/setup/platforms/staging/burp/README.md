# Jar staging (`*.jar` gitignored)

```bash
./scripts/setup/burp/main.sh --fetch-jar -y
./scripts/setup/burp/main.sh --fetch-jar --force -y   # re-download latest
```

Or drop `burpsuite_*.jar` here manually. `burp/main.sh` copies into `BURP_HOME`.

After a successful fetch, older staged jars are offered for removal (`[y/N]`, default **N**).  
Bulk cleanup (keeps newest only):

```bash
./scripts/clean.sh --include-staging -y
```

Path: `scripts/setup/platforms/staging/burp/`.
