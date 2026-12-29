import JSZip from 'jszip'

// ExcelJS expects unprefixed SpreadsheetML tags. Some exporters use x: instead.
export async function readableWorkbook(input:ArrayBuffer){
 const zip=await JSZip.loadAsync(input)
 const xml=await zip.file('xl/workbook.xml')?.async('string')
 if(!xml?.includes('<x:workbook '))return input
 for(const file of zip.file(/^xl\/.*\.xml$/)){
  const source=await file.async('string')
  if(source.includes('xmlns:x="http://schemas.openxmlformats.org/spreadsheetml/2006/main"')){
   zip.file(file.name,source.replace(/<x:tableParts\b[^>]*>[\s\S]*?<\/x:tableParts>/g,'').replace(/<(\/?)x:/g,'<$1').replace('xmlns:x=','xmlns='))
  }
 }
 return zip.generateAsync({type:'arraybuffer'})
}

