import Foundation

extension VBA {
    /// Additional VBA library functions and objects (arrays, strings, dates, Collection, Dictionary, Err, financial helpers).
    static let runtimeExtra = #"""
    var VBA_refs=[];
    function IsMissing(v){ return v===undefined; }
    function StrComp(a,b,m){ a=String(a); b=String(b); if(m===1){ a=a.toLowerCase(); b=b.toLowerCase(); } return a<b?-1:(a>b?1:0); }
    function VBA_erase(a){ return a.map(function(x){ return typeof x==="number"?0:(typeof x==="string"?"":(typeof x==="boolean"?false:null)); }); }
    function VBA_midset(s,st,n,v){ s=String(s); v=String(v); var len=n===undefined?v.length:n; len=Math.min(len,v.length,s.length-st+1); return s.substring(0,st-1)+v.substring(0,len)+s.substring(st-1+len); }
    function VBA_idx(x){ var a=Array.prototype.slice.call(arguments,1); return Array.isArray(x)?a.reduce(function(acc,i){ return acc[i]; },x):x.apply(null,a); }
    function Forms_get(f,c){ return app.getForm(f,c); }
    function Forms_set(f,c,v){ app.setForm(f,c,String(v)); }
    function VBA_div(a,b){ if(Number(b)===0){ var e=new Error("Division by zero"); e.vbNumber=11; throw e; } return a/b; }
    function VBA_dim(d,e){ var n=d[0]+1; var a=new Array(n); for(var i=0;i<n;i++){ a[i]=d.length>1?VBA_dim(d.slice(1),e):e; } return a; }
    function VBA_redim(old,d,e){ var a=VBA_dim(d,e); if(Array.isArray(old)){ for(var i=0;i<Math.min(old.length,a.length);i++) a[i]=old[i]; } return a; }
    function UBound(a){ return a.length-1; }
    function LBound(a){ return 0; }
    function Array_(){ return Array.prototype.slice.call(arguments); }
    function IsArray(v){ return Array.isArray(v); }
    function IsEmpty(v){ return v===undefined; }
    function IsObject(v){ return v!==null&&typeof v==="object"&&!Array.isArray(v); }
    function Split(s,d,l){ var r=String(s).split(d===undefined?" ":d); if(l>0&&r.length>l){ r=r.slice(0,l-1).concat([r.slice(l-1).join(d)]); } return r; }
    function Join(a,d){ return a.join(d===undefined?" ":d); }
    function Filter(a,m,inc){ inc=inc===undefined?true:inc; return a.filter(function(x){ return (String(x).toLowerCase().indexOf(String(m).toLowerCase())>=0)===inc; }); }
    function InStrRev(s,f){ return String(s).toLowerCase().lastIndexOf(String(f).toLowerCase())+1; }
    function StrConv(s,m){ s=String(s); if(m===1) return s.toUpperCase(); if(m===2) return s.toLowerCase(); if(m===3) return s.split(" ").map(function(w){ return w.charAt(0).toUpperCase()+w.slice(1).toLowerCase(); }).join(" "); return s; }
    function String_(n,c){ return new Array(n+1).join(typeof c==="number"?String.fromCharCode(c):String(c).charAt(0)); }
    function Hex(n){ return Math.trunc(n).toString(16).toUpperCase(); }
    function Oct(n){ return Math.trunc(n).toString(8); }
    function CSng(v){ return Number(v); }
    function CCur(v){ return Math.round(Number(v)*10000)/10000; }
    function CDate(v){ return _q("SELECT CDate(?) AS v",[v]); }
    function CVar(v){ return v; }
    function Choose(i){ return arguments[Math.trunc(i)]===undefined||i<1?null:arguments[Math.trunc(i)]; }
    function Switch(){ for(var i=0;i+1<arguments.length;i+=2){ if(arguments[i]) return arguments[i+1]; } return null; }
    function TypeName(v){ if(v===null) return "Null"; if(v===undefined) return "Empty"; if(Array.isArray(v)) return "Variant()"; if(typeof v==="number") return Number.isInteger(v)?"Long":"Double"; if(typeof v==="boolean") return "Boolean"; if(typeof v==="string") return "String"; return "Object"; }
    function Hour(d){ return _q("SELECT Hour(?) AS v",[d]); }
    function Minute(d){ return _q("SELECT Minute(?) AS v",[d]); }
    function Second(d){ return _q("SELECT Second(?) AS v",[d]); }
    function Weekday(d){ return _q("SELECT Weekday(?) AS v",[d]); }
    function DateSerial(y,m,d){ return _q("SELECT DateSerial(?,?,?) AS v",[y,m,d]); }
    function TimeSerial(h,m,s){ return _q("SELECT TimeSerial(?,?,?) AS v",[h,m,s]); }
    function DateValue(d){ return _q("SELECT DateValue(?) AS v",[d]); }
    function DatePart(i,d){ return _q("SELECT DatePart(?,?) AS v",[i,d]); }
    function MonthName(m){ return _q("SELECT MonthName(?) AS v",[m]); }
    function WeekdayName(w){ return _q("SELECT WeekdayName(?) AS v",[w]); }
    function Time_(){ return _q("SELECT time('now','localtime') AS v"); }
    function Timer(){ return Date.now()/1000%86400; }
    function Randomize(){}
    function Environ(n){ return ""; }
    function Log(v){ return Math.log(v); }
    function Exp(v){ return Math.exp(v); }
    function Sin(v){ return Math.sin(v); }
    function Cos(v){ return Math.cos(v); }
    function Tan(v){ return Math.tan(v); }
    function Atn(v){ return Math.atan(v); }
    function DFirst(e,d,c){ return _q("SELECT DFirst(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function DLast(e,d,c){ return _q("SELECT DLast(?,?,?) AS v",[e,d,c===undefined?"":c]); }
    function Pmt(r,n,p,f,t){ return _q("SELECT Pmt(?,?,?,?,?) AS v",[r,n,p,f||0,t||0]); }
    function FV(r,n,p,v,t){ return _q("SELECT FV(?,?,?,?,?) AS v",[r,n,p,v||0,t||0]); }
    function PV(r,n,p,f,t){ return _q("SELECT PV(?,?,?,?,?) AS v",[r,n,p,f||0,t||0]); }
    function NPer(r,p,v,f,t){ return _q("SELECT NPer(?,?,?,?,?) AS v",[r,p,v,f||0,t||0]); }
    function Rate(n,p,v,f,t,g){ return _q("SELECT Rate(?,?,?,?,?,?) AS v",[n,p,v,f||0,t||0,g||0.1]); }
    function SLN(c,s,l){ return (c-s)/l; }
    var vbUpperCase=1,vbLowerCase=2,vbProperCase=3,vbBinaryCompare=0,vbTextCompare=1,vbTrue=-1,vbFalse=0,vbEmpty=0,vbInteger=2,vbLong=3,vbString=8,vbDouble=5,vbNull=1;
    function Collection(){ this.items=[]; this.keys=[]; }
    Collection.prototype.Add=function(v,k){ this.items.push(v); this.keys.push(k===undefined?null:String(k)); };
    Collection.prototype.Item=function(i){ if(typeof i==="string"){ var j=this.keys.indexOf(i); if(j<0) throw new Error("Item not found in collection"); return this.items[j]; } if(i<1||i>this.items.length) throw new Error("Subscript out of range"); return this.items[i-1]; };
    Collection.prototype.Remove=function(i){ if(typeof i==="string"){ i=this.keys.indexOf(i)+1; } this.items.splice(i-1,1); this.keys.splice(i-1,1); };
    Object.defineProperty(Collection.prototype,"Count",{get:function(){ return this.items.length; }});
    Collection.prototype[Symbol.iterator]=function(){ return this.items[Symbol.iterator](); };
    function Dictionary_(){ this.d={}; this.order=[]; }
    Dictionary_.prototype.Add=function(k,v){ if(k in this.d) throw new Error("This key is already associated with an element of this collection"); this.d[k]=v; this.order.push(k); };
    Dictionary_.prototype.Item=function(k){ return this.d[k]; };
    Dictionary_.prototype.Exists=function(k){ return k in this.d; };
    Dictionary_.prototype.Remove=function(k){ delete this.d[k]; this.order=this.order.filter(function(x){ return x!==k; }); };
    Dictionary_.prototype.RemoveAll=function(){ this.d={}; this.order=[]; };
    Dictionary_.prototype.Keys=function(){ return this.order.slice(); };
    Dictionary_.prototype.Items=function(){ var s=this; return this.order.map(function(k){ return s.d[k]; }); };
    Object.defineProperty(Dictionary_.prototype,"Count",{get:function(){ return this.order.length; }});
    function CreateObject(n){ if(/dictionary/i.test(n)) return new Dictionary_(); if(/adodb\.connection/i.test(n)) return new ADODB_Connection(); if(/adodb\.recordset/i.test(n)) return new ADODB_Recordset(); if(/adodb\.command/i.test(n)) return new ADODB_Command(); throw new Error("ActiveX component can't create object: "+n); }
    // ---- DAO / ADO recordsets with editing
    function VBA_tableOf(src){ var m=/^\s*(?:SELECT\s+\*\s+FROM\s+)?\[?([A-Za-z_][\w ]*?)\]?\s*;?\s*$/i.exec(String(src)); return m&&db.tables().some(function(t){ return t.toLowerCase()===m[1].toLowerCase(); })?m[1]:null; }
    function Recordset_(rows,table,src){ this.rows=rows||[]; this.i=0; this.table=table||null; this.src=src||""; this.adding=null; this.edits=null; this.Open_=true; }
    Object.defineProperty(Recordset_.prototype,"EOF",{get:function(){ return this.i>=this.rows.length; }});
    Object.defineProperty(Recordset_.prototype,"BOF",{get:function(){ return this.rows.length===0||this.i<0; }});
    Object.defineProperty(Recordset_.prototype,"RecordCount",{get:function(){ return this.rows.length; }});
    Object.defineProperty(Recordset_.prototype,"State",{get:function(){ return this.Open_?1:0; }});
    Recordset_.prototype.Open=function(src,conn){ var t=VBA_tableOf(src); this.src=String(src); this.table=t; this.rows=t?db.query("SELECT rowid AS _rid, * FROM ["+t+"]"):db.query(String(src)); this.i=0; this.Open_=true; };
    Recordset_.prototype.MoveNext=function(){ this.i++; };
    Recordset_.prototype.MovePrevious=function(){ this.i--; };
    Recordset_.prototype.MoveFirst=function(){ this.i=0; };
    Recordset_.prototype.MoveLast=function(){ this.i=Math.max(this.rows.length-1,0); };
    Recordset_.prototype.Close=function(){ this.Open_=false; };
    Recordset_.prototype.F=function(n){ var r=this.adding||this.rows[this.i]; if(!r) return null; var e=this.edits; if(e){ for(var k in e){ if(k.toLowerCase()===String(n).toLowerCase()) return e[k]; } } if(n in r) return r[n]; for(var k2 in r){ if(k2.toLowerCase()===String(n).toLowerCase()) return r[k2]; } return null; };
    Recordset_.prototype.SetF=function(n,v){ if(!this.table) throw new Error("This recordset is not updateable (open a table or SELECT * FROM table)."); if(this.adding){ this.adding[n]=v; } else { if(!this.edits) throw new Error("Update or CancelUpdate without AddNew or Edit."); this.edits[n]=v; } };
    Recordset_.prototype.Fields=function(n){ var self=this; if(n===undefined){ return {get Count(){ return self.rows.length?Object.keys(self.rows[0]).filter(function(k){ return k!=="_rid"; }).length:0; }}; } return {get Value(){ return self.F(n); }, set Value(v){ self.SetF(n,v); }, get Name(){ return n; }}; };
    Recordset_.prototype.AddNew=function(){ if(!this.table) throw new Error("This recordset is not updateable."); this.adding={}; this.edits=null; };
    Recordset_.prototype.Edit=function(){ if(!this.rows[this.i]) throw new Error("No current record."); this.edits={}; };
    Recordset_.prototype.Update=function(){
      if(this.adding){ var ks=Object.keys(this.adding); if(ks.length){ db.execute("INSERT INTO ["+this.table+"]("+ks.map(function(k){ return "["+k+"]"; }).join(",")+") VALUES("+ks.map(function(){ return "?"; }).join(",")+")", ks.map(function(k){ return this.adding[k]; },this)); } this.adding=null; this.Requery_(); return; }
      if(this.edits){ var ks2=Object.keys(this.edits); if(ks2.length){ db.execute("UPDATE ["+this.table+"] SET "+ks2.map(function(k){ return "["+k+"]=?"; }).join(",")+" WHERE rowid=?", ks2.map(function(k){ return this.edits[k]; },this).concat([this.rows[this.i]._rid])); } this.edits=null; var at=this.i; this.Requery_(); this.i=at; } };
    Recordset_.prototype.CancelUpdate=function(){ this.adding=null; this.edits=null; };
    Recordset_.prototype.Delete=function(){ if(!this.table||!this.rows[this.i]) throw new Error("No current record."); db.execute("DELETE FROM ["+this.table+"] WHERE rowid=?",[this.rows[this.i]._rid]); var at=this.i; this.Requery_(); this.i=at; };
    Recordset_.prototype.Requery_=function(){ this.rows=this.table?db.query("SELECT rowid AS _rid, * FROM ["+this.table+"]"):db.query(this.src); };
    Recordset_.prototype.Requery=function(){ this.Requery_(); this.i=0; };
    Recordset_.prototype.FindFirst=function(c){ var rows=this.table?db.query("SELECT rowid AS _rid, * FROM ["+this.table+"] WHERE "+c):[]; this.NoMatch=rows.length===0; if(rows.length){ for(var j=0;j<this.rows.length;j++){ if(this.rows[j]._rid===rows[0]._rid){ this.i=j; break; } } } };
    var CurrentDb={Execute:function(sql){ return db.execute(sql); }, OpenRecordset:function(src){ var t=VBA_tableOf(src); return new Recordset_(t?db.query("SELECT rowid AS _rid, * FROM ["+t+"]"):db.query(String(src)),t,String(src)); }, RecordsAffected:0};
    function CurrentDb_(){ return CurrentDb; }
    // ADODB
    function ADODB_Connection(){ this.State=0; this.ConnectionString=""; }
    ADODB_Connection.prototype.Open=function(cs){ this.ConnectionString=cs||""; this.State=1; };
    ADODB_Connection.prototype.Close=function(){ this.State=0; };
    ADODB_Connection.prototype.Execute=function(sql){ var t=String(sql); if(/^\s*(select|transform|with)/i.test(t)){ return new Recordset_(db.query(t),null,t); } db.execute(t); return new Recordset_([],null,""); };
    ADODB_Connection.prototype.BeginTrans=function(){ db.execute("SAVEPOINT vba_tx"); };
    ADODB_Connection.prototype.CommitTrans=function(){ db.execute("RELEASE vba_tx"); };
    ADODB_Connection.prototype.RollbackTrans=function(){ db.execute("ROLLBACK TO vba_tx"); db.execute("RELEASE vba_tx"); };
    function ADODB_Recordset(){ Recordset_.call(this,[],null,""); this.Open_=false; }
    ADODB_Recordset.prototype=Object.create(Recordset_.prototype); ADODB_Recordset.prototype.constructor=ADODB_Recordset;
    function ADODB_Command(){ this.CommandText=""; this.ActiveConnection=null; }
    ADODB_Command.prototype.Execute=function(){ return new ADODB_Connection().Execute(this.CommandText); };
    var CurrentProject={Connection:new ADODB_Connection(), Name:"Database"};
    var adOpenStatic=3,adOpenKeyset=1,adOpenDynamic=2,adOpenForwardOnly=0,adLockOptimistic=3,adLockReadOnly=1,adLockPessimistic=2,adCmdText=1,adCmdTable=2;
    var Err={Number:0,Description:"",Source:"",Clear:function(){ this.Number=0; this.Description=""; },Raise:function(n,s,d){ var e=new Error(d||"Application-defined or object-defined error"); e.vbNumber=n; throw e; }};
    """#
    static let extraBuiltins = ["IsMissing", "StrComp", "UBound", "LBound", "Array", "IsArray", "IsEmpty", "IsObject", "Split", "Join", "Filter", "InStrRev", "StrConv", "String", "Hex", "Oct", "CSng", "CCur", "CDate", "CVar", "Choose", "Switch", "TypeName", "Hour", "Minute", "Second", "Weekday", "DateSerial", "TimeSerial", "DateValue", "DatePart", "MonthName", "WeekdayName", "Time", "Timer", "Randomize", "Environ", "Log", "Exp", "Sin", "Cos", "Tan", "Atn", "DFirst", "DLast", "Pmt", "FV", "PV", "NPer", "Rate", "SLN", "Collection", "CreateObject", "CurrentProject", "Connection", "Recordset", "adOpenStatic", "adOpenKeyset", "adOpenDynamic", "adOpenForwardOnly", "adLockOptimistic", "adLockReadOnly", "adLockPessimistic", "adCmdText", "adCmdTable", "State", "AddNew", "Edit", "Update", "CancelUpdate", "Delete", "Requery", "FindFirst", "NoMatch", "ConnectionString", "BeginTrans", "CommitTrans", "RollbackTrans", "CommandText", "ActiveConnection", "Err", "Number", "Description", "Source", "Raise", "Clear", "Add", "Item", "Count", "Exists", "Keys", "Items", "RemoveAll", "Remove", "vbUpperCase", "vbLowerCase", "vbProperCase", "vbBinaryCompare", "vbTextCompare", "vbTrue", "vbFalse", "vbEmpty", "vbInteger", "vbLong", "vbString", "vbDouble", "vbNull"]
}
