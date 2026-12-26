#!/bin/bash
mkdir -p "$HOME/file_portal" "$HOME/pcstorage"
pkill -f "file_portal/portal.py" 2>/dev/null || true
cat > "$HOME/file_portal/portal.py" <<'PYEOF'
#!/usr/bin/env python3
import http.server, socketserver, os, json, base64, urllib.parse, html, secrets

PORT = int(os.environ.get("PORTAL_PORT", "8000"))
TOKEN = os.environ.get("PORTAL_TOKEN") or secrets.token_hex(4)
ROOT = os.path.expanduser(os.environ.get("PORTAL_ROOT", "~/pcstorage"))
os.makedirs(ROOT, exist_ok=True)
P = "/" + TOKEN

def safe_name(n):
    n = os.path.basename(str(n).replace("\\", "/"))
    if not n:
        n = "file"
    if n.startswith("."):
        n = "f" + n
    return n[:150]

def human(sz):
    for unit in ("B","KB","MB","GB"):
        if sz < 1024: return f"{sz:.0f} {unit}" if unit=="B" else f"{sz:.1f} {unit}"
        sz /= 1024
    return f"{sz:.1f} TB"

PAGE = """<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>مخزن المشروع</title><style>
body{font-family:sans-serif;background:#111;color:#eee;max-width:640px;margin:30px auto;padding:0 16px}
h2{font-size:20px}.box{background:#1c1c1c;border:1px solid #333;border-radius:10px;padding:14px;margin-bottom:14px}
button{background:#2563eb;color:#fff;border:0;border-radius:8px;padding:8px 16px;cursor:pointer}
a{color:#7ab7ff;text-decoration:none}.r{display:flex;justify-content:space-between;align-items:center;padding:6px 0;border-bottom:1px solid #2a2a2a;gap:8px}
input[type=file]{color:#eee}#st{color:#9fe29f;min-height:20px;display:block;margin-top:8px}
</style></head><body>
<h2>مخزن المشروع</h2>
<div class="box"><input type="file" id="f"><br><button onclick="up()">ارفع الملف</button><span id="st"></span></div>
<div class="box" id="files">جاري التحميل...</div>
<script>
var BASE = location.pathname.replace(/\\/$/, "");
function esc(s){return s.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;").replace(/'/g,"&#39;");}
async function up(){
  var f=document.getElementById("f").files[0];
  if(!f){document.getElementById("st").textContent="اختار ملف الأول";return;}
  var st=document.getElementById("st");
  st.textContent="جاري الرفع: "+f.name;
  var r=new FileReader();
  r.onload=async function(){
    var d=r.result.split(",")[1];
    try{
      var res=await fetch(BASE+"/up",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({n:f.name,d:d})});
      var j=await res.json();
      st.textContent=j.ok?("اترفع: "+j.name+" ("+j.size+" بايت)"):("فشل الرفع: "+(j.error||""));
      if(j.ok) load();
    }catch(e){st.textContent="فشل الرفع: "+e;}
  };
  r.readAsDataURL(f);
}
function load(){
  fetch(BASE+"/list").then(function(r){return r.text();}).then(function(t){document.getElementById("files").innerHTML=t;});
}
function del(n){if(confirm("تحذف "+n+"؟")){location=BASE+"/del?n="+encodeURIComponent(n);}}
load();
</script></body></html>"""

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def _send(self, code, body=b"", ctype="text/html; charset=utf-8", extra=None):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        if extra:
            for k, v in extra.items(): self.send_header(k, v)
        self.end_headers()
        if body: self.wfile.write(body)
    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        path = u.path
        if not (path == P or path.startswith(P + "/")):
            self._send(404, b"Not Found", "text/plain"); return
        q = urllib.parse.parse_qs(u.query)
        sub = path[len(P):] or "/"
        if sub in ("/", ""):
            self._send(200, PAGE.encode()); return
        if sub == "/list":
            rows = []
            for f in sorted(os.listdir(ROOT)):
                fp = os.path.join(ROOT, f)
                if os.path.isfile(fp):
                    e = html.escape(f, quote=True)
                    rows.append(f'<div class="r"><span>{e} ({human(os.path.getsize(fp))})</span>'
                                f'<span><a href="{P}/dl?n={urllib.parse.quote(f)}">تحميل</a> &nbsp; '
                                f'<a href="#" onclick="del(\'{e}\');return false;">حذف</a></span></div>')
            body = ("<h3>الملفات المخزنة (" + str(len(rows)) + ")</h3>" +
                    ("".join(rows) if rows else "<p>مفيش ملفات لسه. ارفع الأول من فوق.</p>")).encode()
            self._send(200, body); return
        if sub == "/dl":
            name = safe_name(q.get("n", [""])[0])
            fp = os.path.join(ROOT, name)
            if os.path.isfile(fp):
                with open(fp, "rb") as fh: data = fh.read()
                self._send(200, data, "application/octet-stream",
                           {"Content-Disposition": 'attachment; filename="' + name.replace('"','') + '"'})
            else:
                self._send(404, b"Not Found", "text/plain")
            return
        if sub == "/del":
            name = safe_name(q.get("n", [""])[0])
            try: os.remove(os.path.join(ROOT, name))
            except OSError: pass
            self.send_response(302); self.send_header("Location", P + "/"); self.end_headers()
            return
        self._send(404, b"Not Found", "text/plain")
    def do_POST(self):
        u = urllib.parse.urlparse(self.path)
        if u.path != P + "/up":
            self._send(404, b"Not Found", "text/plain"); return
        try:
            ln = int(self.headers.get("Content-Length", "0"))
            if ln > 400_000_000:
                self._send(413, json.dumps({"error": "الملف كبير أوي (الحد 300 ميجا)"}).encode(), "application/json"); return
            data = json.loads(self.rfile.read(ln).decode())
            name = safe_name(data.get("n", ""))
            raw = base64.b64decode(data.get("d", ""))
            with open(os.path.join(ROOT, name), "wb") as f: f.write(raw)
            self._send(200, json.dumps({"ok": 1, "name": name, "size": len(raw)}).encode(), "application/json")
        except Exception as e:
            self._send(500, json.dumps({"error": str(e)}).encode(), "application/json")

socketserver.TCPServer.allow_reuse_address = True
with socketserver.ThreadingTCPServer(("0.0.0.0", PORT), H) as httpd:
    httpd.serve_forever()
PYEOF
if [ -f "$HOME/file_portal/token.txt" ]; then TOKEN=$(cat "$HOME/file_portal/token.txt"); else TOKEN=$(python3 -c "import secrets;print(secrets.token_hex(4))"); echo "$TOKEN" > "$HOME/file_portal/token.txt"; fi
PORT=${PORTAL_PORT:-8000}
cd "$HOME/file_portal"
setsid nohup env PORTAL_TOKEN="$TOKEN" PORTAL_PORT="$PORT" python3 portal.py > portal.log 2>&1 < /dev/null &
sleep 1
if curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:$PORT/$TOKEN" | grep -q 200; then
  echo ""
  echo "PORTAL_UP TOKEN=$TOKEN PORT=$PORT"
  echo "الخطوة الجاية: افتح لينك الـ Preview الخاص بالبورت $PORT من لوحة Daytona وضيف عليه /$TOKEN"
else
  echo "PORTAL_FAIL"
  tail -5 portal.log
fi
