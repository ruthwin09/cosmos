import mongoose from 'mongoose'

// Test and loopback demo adapter. Roll back only keys touched by this command.
export function memory(){
 const tables=new Map()
 let tail=Promise.resolve()
 return fn=>{
  const run=tail.then(async()=>{
   const undo=[]
   const table=t=>{if(!tables.has(t))tables.set(t,new Map());return tables.get(t)}
   try{return await fn({
    categories:admin=>[...table('items').values()].filter(p=>admin||p.active).map(p=>({category:p.category,variant:p.variant.split(' · ')[0]})),
    get:(t,id)=>structuredClone(table(t).get(id)),
    put:(t,row)=>{const m=table(t),k=row._id,old=m.get(k)
     undo.push(()=>old?m.set(k,old):m.delete(k))
     m.set(k,structuredClone(row))},
    list:(t,filter={},limit=50,skip=0,priceOrder=0)=>{
     const result=[]
     const values=priceOrder?[...table(t).values()].sort((a,b)=>priceOrder*(a.price-b.price)||a._id.localeCompare(b._id)):t==='orders'?[...table(t).values()].sort((a,b)=>a._id.localeCompare(b._id)):table(t).values()
     for(const v of values){
      if(!Object.entries(filter).every(([k,x])=>x instanceof RegExp?x.test(v[k]):v[k]===x))continue
      if(skip-->0)continue
      result.push(structuredClone(v))
      if(result.length>=limit)break
     }
     return result
    }
   })}catch(e){undo.reverse().forEach(f=>f());throw e}
  })
  tail=run.catch(()=>{})
  return run
 }
}

export async function atlas(uri){
 await mongoose.connect(uri,{maxPoolSize:10,serverSelectionTimeoutMS:8000})
 const db=mongoose.connection.db
 for(const [name,keys] of [['devices',{owner:1}],['orders',{owner:1,_id:1}],['orders',{driver:1,_id:1}],['orders',{cash:1,_id:1}],['items',{active:1,_id:1}],['items',{category:1,_id:1}],['items',{barcode:1}],['users',{role:1}]]){
  await db.collection(name).createIndex(keys,keys.barcode?{unique:true,sparse:true}:{})
 }
 return fn=>mongoose.connection.transaction(session=>fn({
  categories:admin=>db.collection('items').aggregate([
   {$match:admin?{}:{active:true}},
   {$group:{_id:{category:'$category',variant:{$arrayElemAt:[{$split:['$variant',' · ']},0]}}}},
   {$replaceRoot:{newRoot:'$_id'}}
  ],{session}).toArray(),
  get:(t,_id)=>db.collection(t).findOne({_id},{session}),
  put:(t,row)=>db.collection(t).replaceOne({_id:row._id},row,{upsert:true,session}),
  list:(t,filter={},limit=50,skip=0,priceOrder=0)=>db.collection(t).find(filter,{session}).sort(priceOrder?{price:priceOrder,_id:1}:{_id:1}).skip(skip).limit(limit).toArray()
 }))
}
