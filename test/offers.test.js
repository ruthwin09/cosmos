import test from 'node:test'
import assert from 'node:assert/strict'
import {memory} from '../storage.js'
import {offers,offerRoutes} from '../offers.js'
import {checkout,transition} from '../orders.js'

test('combo pricing, overlapping inventory, release and stale baskets',async()=>{
 const tx=memory()
 let save
 offerRoutes((method,path,role,fn)=>{if(method==='post'){assert.equal(role,'store');save=fn}},tx)
 await tx(async db=>{
  await db.put('settings',{_id:'store',open:true,areas:['577001'],minimum:0,fee:100})
  for(const sku of ['A','B'])await db.put('items',{_id:sku,active:true,name:sku,variant:'one',price:5000,lots:[{id:'x',qty:3,held:0,expiry:'2099-01-01'}]})
 })
 const draft={name:'Duo',active:true,price:12000,lines:[{sku:'A',qty:2},{sku:'B',qty:1}]}
 await assert.rejects(save({...draft,price:15000}))
 await save(draft)
 const [deal]=await tx(db=>offers(db))
 assert.equal(deal.regular,15000)
 const order=(key,price=12000,n=1)=>tx(db=>checkout(db,{_id:'c'},{key,fee:100,address:{name:'Test',street:'Road',phone:'9999999999',pin:'577001'},items:[{sku:deal._id,price,qty:1},{sku:'A',qty:n,price:5000}]}))
 await assert.rejects(order('wrong',1))
 await assert.rejects(order('excess',12000,2))
 const o=await order('ok')
 assert.equal(o.total,17100)
 assert.equal(o.items.find(p=>p.sku==='A').qty,3)
 assert.equal((await tx(db=>offers(db))).length,0)
 await tx(db=>transition(db,{role:'owner',_id:'staff'},o._id,{status:'Rejected',note:'test'}))
 assert.equal((await tx(db=>offers(db))).length,1)
 await save({id:deal._id,toggle:true})
 await assert.rejects(order('paused'))
 await save({...draft,id:deal._id})
 await assert.rejects(order('old'))
})
