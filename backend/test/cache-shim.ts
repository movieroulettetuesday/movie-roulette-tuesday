export function createMemoryCache(): Cache {
  const store = new Map<string, Response>();
  return {
    async match(request: RequestInfo | URL): Promise<Response | undefined> {
      const key = typeof request === "string" ? request : request instanceof URL ? request.toString() : request.url;
      const hit = store.get(key);
      return hit ? hit.clone() : undefined;
    },
    async put(request: RequestInfo | URL, response: Response): Promise<void> {
      const key = typeof request === "string" ? request : request instanceof URL ? request.toString() : request.url;
      store.set(key, response.clone());
    },
    async delete(request: RequestInfo | URL): Promise<boolean> {
      const key = typeof request === "string" ? request : request instanceof URL ? request.toString() : request.url;
      return store.delete(key);
    },
  } as unknown as Cache;
}
