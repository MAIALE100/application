/* Device-local storage only. Image data never travels through a server event. */
(() => {
  const MAX_PHOTOS = 12;
  class CameraGallery {
    constructor(indexedDB = window.indexedDB) { this.indexedDB = indexedDB; }
    async open() {
      if (!this.indexedDB) throw new Error('STORAGE_UNAVAILABLE');
      if (!this.db) this.db = await new Promise((resolve, reject) => {
        const req = this.indexedDB.open('flecity-camera-v1', 1);
        req.onupgradeneeded = () => req.result.createObjectStore('photos', {keyPath:'id'});
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => reject(req.error);
        req.onblocked = () => reject(new Error('STORAGE_UNAVAILABLE'));
      });
      return this.db;
    }
    async transaction(mode, work) {
      const db = await this.open();
      return new Promise((resolve, reject) => {
        const tx = db.transaction('photos', mode);
        let result;
        tx.oncomplete = () => resolve(result);
        tx.onerror = tx.onabort = () => reject(tx.error || new Error('STORAGE_UNAVAILABLE'));
        work(tx.objectStore('photos'), value => { result = value; });
      });
    }
    async list() {
      return this.transaction('readonly', (store, done) => {
        store.getAll().onsuccess = e => done(e.target.result.sort((a,b) => b.createdAt-a.createdAt));
      });
    }
    async add(image, settings) {
      if (typeof image !== 'string' || !/^data:image\/jpeg;base64,[a-zA-Z0-9+/]+=*$/.test(image)
          || image.length > 12*1024*1024) throw new Error('INVALID_PHOTO');
      const record = {id:crypto.randomUUID(), createdAt:Date.now(), image, settings};
      return this.transaction('readwrite', (store, done) => {
        store.getAll().onsuccess = e => {
          const rows = e.target.result.sort((a,b) => a.createdAt-b.createdAt);
          // Transactions serialize across NUI windows; keep a strict order even
          // for two shots in the same millisecond or a clock moving backwards.
          record.createdAt=Math.max(record.createdAt,...rows.map(row=>row.createdAt+1));
          while (rows.length >= MAX_PHOTOS) store.delete(rows.shift().id);
          store.put(record);
          done(record);
        };
      });
    }
    async remove(id) {
      return this.transaction('readwrite', store => store.delete(id));
    }
  }
  window.CameraGallery = CameraGallery;
})();
