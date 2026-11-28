import com.healthmarketscience.jackcess.*;
import com.healthmarketscience.jackcess.util.*;
import java.io.*;
import java.math.BigDecimal;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.*;

/**
 * Command-line bridge between AccessMac (Swift) and Microsoft Access files (.mdb/.accdb) using Jackcess.
 *   inspect FILE                 -> JSON schema (tables, columns, indexes, relationships)
 *   rows FILE TABLE              -> TSV (escaped) rows; first line = column names
 *   write FILE SPECFILE          -> creates a NEW Access file from a tab-separated spec
 */
public class AccessBridge {
    static final DateTimeFormatter DT = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");

    public static void main(String[] a) throws Exception {
        if (a.length < 2) { System.err.println("usage: inspect|rows|write ..."); System.exit(2); }
        try {
            switch (a[0]) {
                case "inspect": inspect(a[1]); break;
                case "rows": rows(a[1], a[2]); break;
                case "dumpall": dumpAll(a[1], a[2]); break;
                case "write": write(a[1], a[2]); break;
                default: System.err.println("unknown command " + a[0]); System.exit(2);
            }
        } catch (Throwable t) {
            System.err.println("ERROR: " + (t.getMessage() == null ? t.toString() : t.getMessage()));
            System.exit(1);
        }
    }

    static Database open(String f, boolean ro) throws IOException {
        Database db = new DatabaseBuilder(new File(f)).setReadOnly(ro).setAutoSync(false).open();
        db.setDateTimeType(DateTimeType.LOCAL_DATE_TIME);
        return db;
    }

    // ---------- JSON helpers ----------
    static String js(String s) {
        if (s == null) return "null";
        StringBuilder b = new StringBuilder("\"");
        for (char c : s.toCharArray()) {
            switch (c) { case '"': b.append("\\\""); break; case '\\': b.append("\\\\"); break; case '\n': b.append("\\n"); break; case '\r': b.append("\\r"); break; case '\t': b.append("\\t"); break;
                default: if (c < 0x20) b.append(String.format("\\u%04x", (int) c)); else b.append(c); }
        }
        return b.append('"').toString();
    }

    static void inspect(String file) throws IOException {
        try (Database db = open(file, true)) { System.out.println(inspectJson(db)); }
    }

    static String inspectJson(Database db) throws IOException {
        {
            StringBuilder o = new StringBuilder("{\"format\":" + js(String.valueOf(db.getFileFormat())) + ",\"tables\":[");
            boolean first = true;
            for (String name : new TreeSet<>(db.getTableNames())) {
                Table t = db.getTable(name);
                if (!first) o.append(','); first = false;
                o.append("{\"name\":").append(js(name)).append(",\"rows\":").append(t.getRowCount()).append(",\"columns\":[");
                Set<String> pk = new HashSet<>();
                try { Index p = t.getPrimaryKeyIndex(); for (Index.Column c : p.getColumns()) pk.add(c.getName()); } catch (IllegalArgumentException e) { /* no PK */ }
                boolean fc = true;
                for (Column c : t.getColumns()) {
                    if (!fc) o.append(','); fc = false;
                    o.append("{\"name\":").append(js(c.getName())).append(",\"type\":").append(js(c.getType().toString()))
                     .append(",\"length\":").append(c.getType() == DataType.TEXT ? c.getLengthInUnits() : 0)
                     .append(",\"scale\":").append(isNum(c) ? c.getScale() : 0)
                     .append(",\"auto\":").append(c.isAutoNumber())
                     .append(",\"hyperlink\":").append(c.isHyperlink())
                     .append(",\"pk\":").append(pk.contains(c.getName()))
                     .append(",\"required\":").append(isRequired(c)).append(",\"description\":").append(js(describe(c))).append('}');
                }
                o.append("],\"indexes\":[");
                boolean fi = true;
                for (Index ix : t.getIndexes()) {
                    if (ix.isPrimaryKey() || ix.isForeignKey()) continue;
                    if (!fi) o.append(','); fi = false;
                    o.append("{\"name\":").append(js(ix.getName())).append(",\"unique\":").append(ix.isUnique()).append(",\"columns\":[");
                    boolean f2 = true; for (Index.Column ic : ix.getColumns()) { if (!f2) o.append(','); f2 = false; o.append(js(ic.getName())); }
                    o.append("]}");
                }
                o.append("]}");
            }
            o.append("],\"relationships\":[");
            boolean fr = true;
            try {
                for (Relationship r : db.getRelationships()) {
                    if (!fr) o.append(','); fr = false;
                    o.append("{\"name\":").append(js(r.getName())).append(",\"parent\":").append(js(r.getFromTable().getName()))
                     .append(",\"child\":").append(js(r.getToTable().getName())).append(",\"parentColumns\":[");
                    boolean a1 = true; for (Column c : r.getFromColumns()) { if (!a1) o.append(','); a1 = false; o.append(js(c.getName())); }
                    o.append("],\"childColumns\":[");
                    a1 = true; for (Column c : r.getToColumns()) { if (!a1) o.append(','); a1 = false; o.append(js(c.getName())); }
                    o.append("],\"enforce\":").append(r.hasReferentialIntegrity()).append(",\"cascadeUpdate\":").append(r.cascadeUpdates())
                     .append(",\"cascadeDelete\":").append(r.cascadeDeletes()).append(",\"oneToOne\":").append(r.isOneToOne()).append('}');
                }
            } catch (Exception e) { /* some files expose no relationship catalog */ }
            o.append("],\"foreign\":").append(foreignObjects(db)).append("}");
            return o.toString();
        }
    }

    /** One JVM launch: writes schema.json, names.txt and one escaped-TSV file per table into DIR. */
    static void dumpAll(String file, String dir) throws IOException {
        Files.createDirectories(Paths.get(dir));
        try (Database db = open(file, true)) {
            Files.write(Paths.get(dir, "schema.json"), inspectJson(db).getBytes(StandardCharsets.UTF_8));
            StringBuilder names = new StringBuilder(); int i = 0;
            for (String name : new TreeSet<>(db.getTableNames())) {
                Table t = db.getTable(name);
                String fn = "t_" + (i++) + ".tsv";
                names.append(fn).append('\t').append(esc(name)).append('\n');
                try (PrintStream out = new PrintStream(new BufferedOutputStream(new FileOutputStream(Paths.get(dir, fn).toFile()), 1 << 16), false, "UTF-8")) {
                    List<String> hdr = new ArrayList<>(); for (Column c : t.getColumns()) hdr.add(esc(c.getName()));
                    out.print(String.join("\t", hdr)); out.print("\n");
                    for (Row r : t) {
                        StringBuilder b = new StringBuilder(); boolean f = true;
                        for (Column c : t.getColumns()) { if (!f) b.append('\t'); f = false; Object v; try { v = r.get(c.getName()); } catch (Exception e) { v = null; } b.append(cell(v)); }
                        out.print(b); out.print("\n");
                    }
                }
            }
            Files.write(Paths.get(dir, "names.txt"), names.toString().getBytes(StandardCharsets.UTF_8));
        }
    }
    static String describe(Column c) { try { Object d = c.getProperties().getValue(PropertyMap.DESCRIPTION_PROP); return d == null ? "" : d.toString(); } catch (Exception e) { return ""; } }

    /** Objects stored in the file that AccessMac cannot read or preserve (queries, forms, reports, macros, modules). */
    static String foreignObjects(Database db) {
        StringBuilder b = new StringBuilder("["); boolean f = true;
        try {
            for (Row r : ((com.healthmarketscience.jackcess.impl.DatabaseImpl) db).getSystemCatalog()) {
                Object n = r.get("Name"), ty = r.get("Type");
                if (n == null || ty == null) continue;
                String name = n.toString(); int type = ((Number) ty).intValue();
                if (name.startsWith("~") || name.startsWith("MSys")) continue;
                String kind = type == 5 ? "Query" : type == -32768 ? "Form" : type == -32764 ? "Report" : type == -32766 ? "Macro" : type == -32761 ? "Module" : null;
                if (kind == null) continue;
                if (!f) b.append(','); f = false;
                b.append("{\"name\":").append(js(name)).append(",\"kind\":").append(js(kind)).append('}');
            }
        } catch (Exception e) { /* catalog unreadable: report none */ }
        return b.append(']').toString();
    }

    static boolean isNum(Column c) { DataType t = c.getType(); return t == DataType.NUMERIC || t == DataType.MONEY; }
    static boolean isRequired(Column c) { try { Object p = c.getProperties().getValue(PropertyMap.REQUIRED_PROP); return p instanceof Boolean && (Boolean) p; } catch (Exception e) { return false; } }

    // ---------- rows ----------
    static String esc(String s) { return s.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n").replace("\r", "\\r"); }

    static String cell(Object v) {
        if (v == null) return "\\N";
        if (v instanceof Byte) return String.valueOf(((Byte) v) & 0xFF);      // Access Byte is unsigned (0-255)
        if (v instanceof Boolean) return ((Boolean) v) ? "1" : "0";
        if (v instanceof LocalDateTime) return ((LocalDateTime) v).format(DT);
        if (v instanceof java.util.Date) return LocalDateTime.ofInstant(((java.util.Date) v).toInstant(), ZoneId.systemDefault()).format(DT);
        if (v instanceof byte[]) return "base64:" + Base64.getEncoder().encodeToString((byte[]) v);
        if (v instanceof BigDecimal) return ((BigDecimal) v).toPlainString();
        if (v instanceof com.healthmarketscience.jackcess.complex.ComplexValue || v instanceof com.healthmarketscience.jackcess.complex.ComplexValueForeignKey) return "\\N";
        return esc(String.valueOf(v));
    }

    static void rows(String file, String table) throws IOException {
        try (Database db = open(file, true)) {
            Table t = db.getTable(table);
            if (t == null) throw new IOException("Table not found: " + table);
            PrintStream out = new PrintStream(new BufferedOutputStream(System.out, 1 << 16), false, "UTF-8");
            List<String> names = new ArrayList<>(); for (Column c : t.getColumns()) names.add(esc(c.getName()));
            out.print(String.join("\t", names)); out.print("\n");
            for (Row r : t) {
                StringBuilder b = new StringBuilder(); boolean f = true;
                for (Column c : t.getColumns()) { if (!f) b.append('\t'); f = false; Object v;
                    try { v = r.get(c.getName()); } catch (Exception e) { v = null; } b.append(cell(v)); }
                out.print(b); out.print("\n");
            }
            out.flush();
        }
    }

    // ---------- write ----------
    static String unesc(String s) {
        if (s.equals("\\N")) return null;
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '\\' && i + 1 < s.length()) { char n = s.charAt(++i); b.append(n == 't' ? '\t' : n == 'n' ? '\n' : n == 'r' ? '\r' : n); } else b.append(c);
        }
        return b.toString();
    }
    static class ColSpec { String name, type, desc = ""; boolean pk, req, auto; int len; }
    static class TblSpec { String name; List<ColSpec> cols = new ArrayList<>(); List<String[]> idx = new ArrayList<>(); List<String[]> data = new ArrayList<>(); }

    static void write(String file, String spec) throws Exception {
        List<String> lines = Files.readAllLines(Paths.get(spec), StandardCharsets.UTF_8);
        Database.FileFormat fmt = file.toLowerCase().endsWith(".mdb") ? Database.FileFormat.V2000 : Database.FileFormat.V2016;
        List<TblSpec> tables = new ArrayList<>(); List<String[]> rels = new ArrayList<>(); TblSpec cur = null;
        for (String ln : lines) {
            if (ln.isEmpty()) continue;
            String[] p = ln.split("\t", -1);
            switch (p[0]) {
                case "FORMAT": fmt = Database.FileFormat.valueOf(p[1]); break;
                case "T": cur = new TblSpec(); cur.name = unesc(p[1]); tables.add(cur); break;
                case "C": { ColSpec c = new ColSpec(); c.name = unesc(p[1]); c.type = p[2]; c.pk = p[3].equals("1"); c.req = p[4].equals("1"); c.auto = p[5].equals("1"); c.len = Integer.parseInt(p[6]); if (p.length > 7) c.desc = unesc(p[7]) == null ? "" : unesc(p[7]); cur.cols.add(c); break; }
                case "U": case "I": cur.idx.add(p); break;
                case "D": cur.data.add(Arrays.copyOfRange(p, 1, p.length)); break;
                case "REL": rels.add(p); break;
                default: throw new IOException("Bad spec line: " + p[0]);
            }
        }
        File f = new File(file);
        if (f.exists() && !f.delete()) throw new IOException("Cannot replace " + file);
        try (Database db = new DatabaseBuilder(f).setFileFormat(fmt).setAutoSync(false).create()) {
            db.setDateTimeType(DateTimeType.LOCAL_DATE_TIME);
            db.setAllowAutoNumberInsert(true);
            for (TblSpec t : tables) {
                TableBuilder tb = new TableBuilder(t.name);
                List<String> pks = new ArrayList<>();
                for (ColSpec c : t.cols) {
                    ColumnBuilder cb = new ColumnBuilder(c.name);
                    switch (c.type) {
                        case "TEXT": cb.setType(DataType.TEXT).setLengthInUnits(Math.max(1, Math.min(c.len <= 0 ? 255 : c.len, 255))); break;
                        case "MEMO": cb.setType(DataType.MEMO); break;
                        case "HYPERLINK": cb.setType(DataType.MEMO).setHyperlink(true); break;
                        case "LONG": cb.setType(DataType.LONG); if (c.auto) cb.setAutoNumber(true); break;
                        case "BYTE": cb.setType(DataType.BYTE); break;
                        case "INT": cb.setType(DataType.INT); break;
                        case "BIGINT": cb.setType(DataType.NUMERIC).setPrecision(28).setScale(0); break;
                        case "DOUBLE": cb.setType(DataType.DOUBLE); break;
                        case "FLOAT": cb.setType(DataType.FLOAT); break;
                        case "MONEY": cb.setType(DataType.MONEY); break;
                        case "DATE": cb.setType(DataType.SHORT_DATE_TIME); break;
                        case "BOOL": cb.setType(DataType.BOOLEAN); break;
                        case "OLE": cb.setType(DataType.OLE); break;
                        default: throw new IOException("Unknown column type " + c.type);
                    }
                    if (!c.desc.isEmpty()) cb.putProperty(PropertyMap.DESCRIPTION_PROP, c.desc);
                    if (c.req && !c.pk) cb.putProperty(PropertyMap.REQUIRED_PROP, Boolean.TRUE);
                    tb.addColumn(cb);
                    if (c.pk) pks.add(c.name);
                }
                if (!pks.isEmpty()) { IndexBuilder ib = new IndexBuilder(IndexBuilder.PRIMARY_KEY_NAME); for (String k : pks) ib.addColumns(k); ib.setPrimaryKey(); tb.addIndex(ib); }
                for (String[] ix : t.idx) {
                    IndexBuilder ib = new IndexBuilder(unesc(ix[1]));
                    for (String k : ix[2].split(",")) ib.addColumns(unesc(k));
                    if (ix[0].equals("U")) ib.setUnique();
                    tb.addIndex(ib);
                }
                tb.toTable(db);
            }
            for (TblSpec t : tables) {
                Table tbl = db.getTable(t.name);
                List<? extends Column> cols = tbl.getColumns();
                for (String[] r : t.data) {
                    Object[] row = new Object[cols.size()];
                    for (int i = 0; i < cols.size(); i++) row[i] = i < r.length ? convert(unesc(r[i]), t.cols.get(i).type) : null;
                    tbl.addRow(row);
                }
            }
            for (String[] r : rels) {
                RelationshipBuilder rb = new RelationshipBuilder(db.getTable(unesc(r[2])), db.getTable(unesc(r[4])))
                        .addColumns(unesc(r[3]), unesc(r[5])).setName(unesc(r[1]));
                if (r[6].equals("1")) rb.setReferentialIntegrity();
                if (r[7].equals("1")) rb.setCascadeUpdates();
                if (r[8].equals("1")) rb.setCascadeDeletes();
                rb.toRelationship(db);
            }
            db.flush();
        }
        System.out.println("OK " + tables.size() + " tables, " + rels.size() + " relationships");
    }

    static Object convert(String v, String type) {
        if (v == null) return null;
        switch (type) {
            case "LONG": return v.isEmpty() ? null : (Object) (int) Double.parseDouble(v);
            case "BYTE": return v.isEmpty() ? null : (Object) (byte) (int) Double.parseDouble(v);
            case "INT": return v.isEmpty() ? null : (Object) (short) (int) Double.parseDouble(v);
            case "BIGINT": return v.isEmpty() ? null : new BigDecimal(v);
            case "DOUBLE": return v.isEmpty() ? null : Double.valueOf(v);
            case "FLOAT": return v.isEmpty() ? null : Float.valueOf(v);
            case "MONEY": return v.isEmpty() ? null : new BigDecimal(v);
            case "BOOL": return v.equals("1") || v.equalsIgnoreCase("true") || v.equalsIgnoreCase("yes");
            case "DATE": if (v.isEmpty()) return null; return v.length() > 10 ? LocalDateTime.parse(v.replace(' ', 'T')) : LocalDate.parse(v).atStartOfDay();
            case "OLE": return v.startsWith("base64:") ? Base64.getDecoder().decode(v.substring(7)) : null;
            default: return v;
        }
    }
}
