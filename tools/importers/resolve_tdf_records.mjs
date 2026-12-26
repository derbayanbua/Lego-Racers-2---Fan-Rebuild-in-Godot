// Relative table semantics: original loader004cc300 adds record-buffer base;
// writer004cbf30 subtracts it. Caller supplies independently bounded spans.
export function resolveTdfRecordOrder(data,{recordsOffset,recordCount,tableOffset}) {
 if(!Buffer.isBuffer(data))throw Error('Expected Buffer');
 for(const n of [recordsOffset,recordCount,tableOffset])if(!Number.isSafeInteger(n)||n<0)throw Error('Invalid span');
 const stride=0x120;
 if(recordsOffset+recordCount*stride>data.length||tableOffset+recordCount*4>data.length)throw Error('Truncated span');
 const order=[];
 for(let i=0;i<recordCount;i++){
  const relative=data.readUInt32LE(tableOffset+i*4);
  if(relative%stride!==0||relative/stride>=recordCount)throw Error('Invalid relative record reference');
  order.push({slot:i,relative_offset:relative,record_index:relative/stride,file_offset:recordsOffset+relative});
 }
 return order;
}
