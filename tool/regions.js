// Dynamic scripts can also load from the offline ZIP opened via file:.
window.irisRegion = async function(name) {
  const data = await new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'packages/iris_studio/regions/' + name + '.js';
    script.receive = value => { script.remove(); resolve(value); };
    script.onerror = () => { script.remove(); reject(new Error('Missing region')); };
    document.head.append(script);
  });
  const binary = atob(data);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < bytes.length; i++) bytes[i] = binary.charCodeAt(i);
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
  return new Uint8Array(await new Response(stream).arrayBuffer());
};
