function fak(n){return n<=1?1:n*fak(n-1)}console.log(fak(5),fak(20),fak(25));
const prim=n=>{const r=[];for(let i=2;r.length<n;i++)if(r.every(p=>i%p))r.push(i);return r};console.log(prim(10));
function bubble(a){const l=[...a];for(let i=0;i<l.length;i++)for(let j=0;j<l.length-1-i;j++)if(l[j]>l[j+1])[l[j],l[j+1]]=[l[j+1],l[j]];return l}
console.log(bubble([5,3,8,1]));
class Node_{constructor(v){this.v=v;this.next=null}}
class Liste{constructor(){this.kopf=null;this.n=0}add(v){const k=new Node_(v);if(!this.kopf)this.kopf=k;else{let c=this.kopf;while(c.next)c=c.next;c.next=k}this.n++;return this}}
const l=new Liste().add(1).add(2).add(3);console.log(l,l.n);
console.log([1,2,3].map(String),['1','2','3'].map(Number),['1','2','3'].map(parseInt));
const pers={n:'A',g(){return this.n},h:function(){return this?.n},'mit leer':1,[`k${1}`]:2};console.log(pers.g(),pers.h(),pers);
const {g}=pers;console.log(typeof g);
console.log(pers?.x?.y,pers.x?.(),pers.g?.(),pers?.['n']);
setTimeout(()=>console.log('spät'),10);setTimeout(()=>console.log('früher'),0);console.log('zuerst');
let zz=3;const iv=setInterval(()=>{console.log('tick',zz);if(--zz==0)clearInterval(iv)},5);
console.log([..."häß"].length,'ß'.toUpperCase(),'a\tb','it\'s',["it's",'"'],'\u00e4\x41');
const it={from:1,to:3,[Symbol.iterator](){let c=this.from,t=this.to;return{next:()=>c<=t?{value:c++,done:false}:{value:undefined,done:true}}}};
console.log([...it],Math.max(...it));
console.log('2024-01-15'.match(/(\d+)-(\d+)/).slice(1),/a(b)?/.exec('ac'),[...'a1b2'.matchAll(/[a-z](\d)/g)].map(m=>m[1]),/x/i.test('X'),'a b  c'.split(/\s+/),'Test'.search(/s/));
console.log(typeof x1,(function n(k){return k?n(k-1):'e'})(3));var x1=1;
console.log(h1());function h1(){return 'hoch'}
try{tdz;let tdz=1}catch(e){console.log(e.message)}
console.log([1,2,3,4].findLast(x=>x%2),[1,2].concat(3,[4]),[5,1].at(-1),[1,2,3].lastIndexOf(3),[1,2,3,4,5].splice(1,2),[[1,2],[3]].flatMap(x=>x));
const arr=[1,2,3];arr.length=1;arr[3]=4;console.log(arr,arr.length);arr.foo=1;console.log(arr);
const cyc={a:1};cyc.self=cyc;console.log(cyc);
console.log(Object.freeze({a:1}),(()=>{const o=Object.freeze({a:1});o.a=2;return o.a})());
console.log(new Error('x').message,[new Error('q')].length,Symbol('s'),{[Symbol('t')]:1});
console.log(new Date(2024,0,31,12,5).getMonth(),new Date('2024-02-29').toISOString(),new Date(0).toISOString(),new Date(2024,0,31).getDay(),JSON.stringify(new Date(0)));
console.log('%s ist %d Jahre','Ada',36,'extra');console.log('%o%%',5);
console.log([undefined,null],[[]],{},[{}],[[[[1]]]],{a:{b:{c:{}}}},{a:{b:{c:{d:1}}}},new (class Foo{}),new (class{x=1}));
console.table([{a:1,b:'x'},{a:2,c:true}]);console.table([1,2]);
console.group('G');console.log('in\nzwei');console.groupEnd();console.log('aus');
var self1=this;let count=0;label:{count++;if(count)break label;count=99}console.log(count);
console.log([3,2,1].sort().toString(),String([1,[2,3]]),String({}),`${[1,2]}`,[1,2]+'',{}+'');
console.log(Number.MAX_SAFE_INTEGER,Number.EPSILON>0,(25).toString(36),(0.5).toString(2),(1e21).toLocaleString===undefined,isNaN('a'),Number(''),Number(null),Number([5]),Number(true));
console.log(((a,b)=>a+b).call(null,1,2),Math.max.apply(null,[1,2]),(function(){return this.x}).bind({x:5})());
let str='';for(let i=1;i<=15;i++)str+=(i%15==0?'FizzBuzz':i%5==0?'Buzz':i%3==0?'Fizz':i)+' ';console.log(str);
console.log([10,9,8].entries().next(),Object.fromEntries([['a',1]]),[..."ab"].entries().toArray?.()??0);
function Alt(n){this.n=n}Alt.prototype.hi=function(){return 'hi '+this.n};const al=new Alt('z');console.log(al.hi(),al,Alt.prototype.constructor===Alt,al instanceof Alt);
console.log(new Set(['a',{b:1}]),new Map([[{a:1},'x']]),new Set(),new Map());
console.log("a".localeCompare("b"),['ä','z','a'].sort((a,b)=>a.localeCompare(b)),'x'.codePointAt(0),'abc'.substring(2,0),'abc'.substr(1,1));
var {length}='hallo';console.log(length,void 0,(1,2),[,1],delete pers.n,pers.n,'g' in pers,'zz' in pers);
console.log(Array.from('abc'),Array.of(7),Array.isArray([]),[1,2,3].fill(0,1),[..."ab"].keys().next().value,[3,1,2].toSorted(),[1,2,3].with(0,9));
if(1)console.log('ja');else console.log('nein')
const lang='x'.repeat(70);console.log([lang,lang],{a:lang});
console.log(Array.from({length:120},(_,i)=>i));
console.log([1.25,100,3],[true,false,true,true,false,true,true,false]);
console.log({f(){},g:()=>{},h:class Q{},i:Math.max,j:/a/g,k:new Date(0),l:1n,m:Symbol.iterator});
console.log(((x)=>x*2)(4),(x=>({x}))(1),!(1&&0),-(-3),+true,-'5');
label2: while(1){break label2}
console.log('ende')
