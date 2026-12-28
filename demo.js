import {register} from './auth.js'
import {saveItem} from './catalog.js'
export async function seed(tx){
 for(const [role,phone,name] of [['admin','9000000001','Admin'],['owner','9000000004','Owner'],['driver','9000000002','Kiran'],['customer','9000000003','Anu']])
  await register(tx,{phone,name,password:'cosmos-demo'},role)
 await tx(async db=>{
  await db.put('settings',{_id:'store',open:true,areas:['577001','577002','577003','577004','577005'],phone:'9000000001',minimum:0,minutes:30,fee:2500})
  const products=[
   ['Velvet Lip Colour','Lips','Rosewood|Cherry|Nude',349],
   ['Dew Serum','Skin','30 ml|60 ml',599],
   ['Satin Blush','Face','Apricot|Peony',429],
   ['Soft Kohl','Eyes','Black|Brown',199],
   ['Petal Mist','Fragrance','50 ml',799],
   ['Milk Cleanser','Skin','100 ml',289],
   ['Gloss Lacquer','Nails','Berry|Coral',129],
   ['Silk Shampoo','Hair','200 ml',399]]
  for(const [name,category,variants,rs] of products){
   for(const variant of variants.split('|')){
    const sku='CS-'+name.slice(0,3).toUpperCase()+'-'+variant.slice(0,3).toUpperCase()
    await saveItem(db,{sku,name,category,variant,brand:'COSMOS',stock:20,price:rs*100,batch:'A',expiry:'2032-12-31'},'demo')
   }
  }
 })
}
