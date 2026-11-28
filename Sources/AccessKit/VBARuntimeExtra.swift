import Foundation

extension VBA {
    /// Additional VBA library functions and objects (arrays, strings, dates, Collection, Dictionary, Err, financial helpers).
    static let runtimeExtra = #"""
    var VBA_refs=[];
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
    function CreateObject(n){ if(/dictionary/i.test(n)) return new Dictionary_(); throw new Error("ActiveX component can't create object: "+n); }
    var Err={Number:0,Description:"",Source:"",Clear:function(){ this.Number=0; this.Description=""; },Raise:function(n,s,d){ var e=new Error(d||"Application-defined or object-defined error"); e.vbNumber=n; throw e; }};
    """#
    static let extraBuiltins = ["UBound", "LBound", "Array", "IsArray", "IsEmpty", "IsObject", "Split", "Join", "Filter", "InStrRev", "StrConv", "String", "Hex", "Oct", "CSng", "CCur", "CDate", "CVar", "Choose", "Switch", "TypeName", "Hour", "Minute", "Second", "Weekday", "DateSerial", "TimeSerial", "DateValue", "DatePart", "MonthName", "WeekdayName", "Time", "Timer", "Randomize", "Environ", "Log", "Exp", "Sin", "Cos", "Tan", "Atn", "DFirst", "DLast", "Pmt", "FV", "PV", "NPer", "Rate", "SLN", "Collection", "CreateObject", "Err", "Number", "Description", "Source", "Raise", "Clear", "Add", "Item", "Count", "Exists", "Keys", "Items", "RemoveAll", "Remove", "vbUpperCase", "vbLowerCase", "vbProperCase", "vbBinaryCompare", "vbTextCompare", "vbTrue", "vbFalse", "vbEmpty", "vbInteger", "vbLong", "vbString", "vbDouble", "vbNull"]
}
