package main

/*
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
*/
import "C"

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"unsafe"

	"libgocryptfs/v2/internal/configfile"
	"libgocryptfs/v2/internal/nametransform"
	"libgocryptfs/v2/internal/stupidgcm"
	"libgocryptfs/v2/internal/syscallcompat"
)

// Read-only C API for Gocryptor (Dart FFI + JNI video data source).
//
// Paths are slash-separated and rooted at the vault: "/" is the vault root,
// "/dir/file.jpg" addresses a file inside the vault.
//
// Return conventions:
//   session ids >= 0, -1 on failure
//   file handles >= 0, negative on failure
//   gcf_api_read: >0 bytes read, 0 on EOF, <0 on error
//   gcf_api_check_vault: 1 if a readable gocryptfs.conf is present, else 0

// sessionMu serialises volume close against in-flight reads/listings.
var sessionMu sync.RWMutex

func setErr(buf *C.char, n C.int, msg string) {
	if buf == nil || n <= 0 {
		return
	}
	b := unsafe.Slice((*byte)(unsafe.Pointer(buf)), int(n))
	if len(msg) > int(n)-1 {
		msg = msg[:int(n)-1]
	}
	copy(b, msg)
	b[len(msg)] = 0
}

//export gcf_api_free
func gcf_api_free(p unsafe.Pointer) {
	if p != nil {
		C.free(p)
	}
}

//export gcf_api_check_vault
func gcf_api_check_vault(cpath *C.char) C.int {
	root := C.GoString(cpath)
	if _, err := configfile.Load(filepath.Join(root, configfile.ConfDefaultName)); err != nil {
		return 0
	}
	return 1
}

//export gcf_api_open
func gcf_api_open(cpath *C.char, cpass *C.char, passLen C.int, errBuf *C.char, errLen C.int) C.int {
	root := C.GoString(cpath)
	if root == "" {
		setErr(errBuf, errLen, "empty vault path")
		return -1
	}
	cf, err := configfile.Load(filepath.Join(root, configfile.ConfDefaultName))
	if err != nil {
		setErr(errBuf, errLen, "not a gocryptfs vault: "+err.Error())
		return -1
	}
	if cf.FIDO2 != nil || cf.IsFeatureFlagSet(configfile.FlagFIDO2) {
		setErr(errBuf, errLen, "FIDO2-protected vaults are not supported")
		return -3
	}

	var password []byte
	if cpass != nil && passLen > 0 {
		password = C.GoBytes(unsafe.Pointer(cpass), passLen)
	} else {
		password = []byte{}
	}
	masterkey, err := cf.GetMasterkey(password, nil, nil)
	wipe(password)
	if err != nil {
		setErr(errBuf, errLen, "wrong password or corrupted vault config")
		return -2
	}
	if len(masterkey) == 0 {
		setErr(errBuf, errLen, "vault has no master key")
		return -1
	}

	sessionMu.Lock()
	sid := registerNewVolume(root, masterkey, cf)
	sessionMu.Unlock()
	wipe(masterkey)
	if sid < 0 {
		setErr(errBuf, errLen, "unsupported vault encryption configuration")
		return -3
	}
	return C.int(sid)
}

//export gcf_api_close
func gcf_api_close(sid C.int) {
	sessionMu.Lock()
	defer sessionMu.Unlock()
	gcf_close(int(sid))
}

type apiEntry struct {
	Name  string `json:"name"`
	Mode  uint32 `json:"mode"`
	Size  uint64 `json:"size"`
	Mtime int64  `json:"mtime"`
}

func volumePath(dir, name string) string {
	if dir == "" {
		dir = "/"
	}
	if dir == "/" {
		return "/" + name
	}
	return strings.TrimSuffix(dir, "/") + "/" + name
}

//export gcf_api_list
func gcf_api_list(sid C.int, cdir *C.char, errBuf *C.char, errLen C.int) *C.char {
	dir := C.GoString(cdir)
	if dir == "" {
		dir = "/"
	}
	sessionMu.RLock()
	defer sessionMu.RUnlock()

	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return nil
	}
	volume := value.(*Volume)
	fh, err := volume.rootNode.OpendirHandle(dir)
	if err != nil {
		setErr(errBuf, errLen, "cannot open folder: "+err.Error())
		return nil
	}
	entries := make([]apiEntry, 0, 16)
	for {
		de := fh.Readdirent()
		if de == nil {
			break
		}
		if de.Name == "." || de.Name == ".." {
			continue
		}
		e := apiEntry{Name: de.Name, Mode: de.Mode}
		if st, err := volume.rootNode.Lookup(volumePath(dir, de.Name)); err == nil {
			e.Mode = uint32(st.Mode)
			e.Size = uint64(st.Size)
			e.Mtime = int64(st.Mtim.Sec)
		}
		entries = append(entries, e)
	}
	fh.Release()

	js, err := json.Marshal(entries)
	if err != nil {
		setErr(errBuf, errLen, "cannot encode folder listing")
		return nil
	}
	return C.CString(string(js))
}

//export gcf_api_stat
func gcf_api_stat(sid C.int, cpath *C.char, outMode *C.uint32_t, outSize *C.uint64_t, outMtime *C.int64_t) C.int {
	p := C.GoString(cpath)
	if p == "" {
		p = "/"
	}
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		return -1
	}
	volume := value.(*Volume)
	st, err := volume.rootNode.Lookup(p)
	if err != nil {
		return -1
	}
	if outMode != nil {
		*outMode = C.uint32_t(st.Mode)
	}
	if outSize != nil {
		*outSize = C.uint64_t(st.Size)
	}
	if outMtime != nil {
		*outMtime = C.int64_t(st.Mtim.Sec)
	}
	return 0
}

//export gcf_api_open_file
func gcf_api_open_file(sid C.int, cpath *C.char, errBuf *C.char, errLen C.int) C.int {
	p := C.GoString(cpath)
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	fh, err := volume.rootNode.Open(p, uint32(syscall.O_RDONLY))
	if err != nil {
		setErr(errBuf, errLen, "cannot open file: "+err.Error())
		return -1
	}
	h := volume.registerFileHandle(fh)
	return C.int(h)
}

//export gcf_api_read
func gcf_api_read(sid C.int, handle C.int, offset C.uint64_t, buf unsafe.Pointer, length C.int) C.int {
	if buf == nil || length <= 0 {
		return 0
	}
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		return -1
	}
	volume := value.(*Volume)
	volume.handlesLock.RLock()
	f, ok := volume.fileHandles[int(handle)]
	volume.handlesLock.RUnlock()
	if !ok || f == nil {
		return -1
	}
	dst := unsafe.Slice((*byte)(buf), int(length))
	out, err := f.Read(dst, uint64(offset))
	if err != nil && !errors.Is(err, io.EOF) {
		return -1
	}
	return C.int(len(out))
}

//export gcf_api_close_file
func gcf_api_close_file(sid C.int, handle C.int) {
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		return
	}
	volume := value.(*Volume)
	volume.handlesLock.Lock()
	defer volume.handlesLock.Unlock()
	if f, ok := volume.fileHandles[int(handle)]; ok {
		f.Release()
		delete(volume.fileHandles, int(handle))
	}
}


// ---------------- write / mutation API ----------------

// gcf_api_create_volume initialises a new gocryptfs v2 volume in an existing folder.
// Returns 0 on success, negative on failure.
//
//export gcf_api_create_volume
func gcf_api_create_volume(cpath *C.char, cpass *C.char, passLen C.int, errBuf *C.char, errLen C.int) C.int {
	root := C.GoString(cpath)
	if root == "" {
		setErr(errBuf, errLen, "empty folder path")
		return -1
	}
	confPath := filepath.Join(root, configfile.ConfDefaultName)
	if _, err := os.Stat(confPath); err == nil {
		setErr(errBuf, errLen, "folder already contains a gocryptfs vault")
		return -1
	}
	if st, err := os.Stat(root); err != nil || !st.IsDir() {
		setErr(errBuf, errLen, "folder does not exist")
		return -1
	}

	var password []byte
	if cpass != nil && passLen > 0 {
		password = C.GoBytes(unsafe.Pointer(cpass), passLen)
	} else {
		setErr(errBuf, errLen, "password cannot be empty")
		return -1
	}
	useXChaCha := !stupidgcm.HasAESGCMHardwareSupport()
	err := configfile.Create(&configfile.CreateArgs{
		Filename:           confPath,
		Password:           password,
		PlaintextNames:     false,
		LogN:               18,
		Creator:            "gocryptor 0.1.0",
		AESSIV:             false,
		DeterministicNames: false,
		XChaCha20Poly1305:  useXChaCha,
		LongNameMax:        255,
		Masterkey:          nil,
	}, nil)
	wipe(password)
	if err != nil {
		setErr(errBuf, errLen, "could not create vault config: "+err.Error())
		return -1
	}
	dirfd, err := syscall.Open(root, syscall.O_DIRECTORY|syscallcompat.O_PATH, 0)
	if err != nil {
		setErr(errBuf, errLen, "cannot open vault folder: "+err.Error())
		return -1
	}
	defer syscall.Close(dirfd)
	if err := nametransform.WriteDirIVAt(dirfd); err != nil {
		setErr(errBuf, errLen, "cannot write directory IV: "+err.Error())
		return -1
	}
	return 0
}

//export gcf_api_mkdir
func gcf_api_mkdir(sid C.int, cpath *C.char, mode C.uint32_t, errBuf *C.char, errLen C.int) C.int {
	p := C.GoString(cpath)
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	if err := volume.rootNode.Mkdir(p, uint32(mode)); err != nil {
		setErr(errBuf, errLen, "cannot create folder: "+err.Error())
		return -1
	}
	return 0
}

//export gcf_api_create_file
func gcf_api_create_file(sid C.int, cpath *C.char, mode C.uint32_t, errBuf *C.char, errLen C.int) C.int {
	p := C.GoString(cpath)
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	fh, err := volume.rootNode.Create(p, uint32(syscall.O_RDWR), uint32(mode))
	if err != nil {
		setErr(errBuf, errLen, "cannot create file: "+err.Error())
		return -1
	}
	h := volume.registerFileHandle(fh)
	return C.int(h)
}

//export gcf_api_write
func gcf_api_write(sid C.int, handle C.int, offset C.uint64_t, buf unsafe.Pointer, length C.int) C.int {
	if buf == nil || length <= 0 {
		return 0
	}
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		return -1
	}
	volume := value.(*Volume)
	volume.handlesLock.RLock()
	f, ok := volume.fileHandles[int(handle)]
	volume.handlesLock.RUnlock()
	if !ok || f == nil {
		return -1
	}
	src := unsafe.Slice((*byte)(buf), int(length))
	n, err := f.Write(src, int64(offset))
	if err != nil {
		return -1
	}
	return C.int(n)
}

//export gcf_api_unlink
func gcf_api_unlink(sid C.int, cpath *C.char, errBuf *C.char, errLen C.int) C.int {
	p := C.GoString(cpath)
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	if err := volume.rootNode.Unlink(p); err != nil {
		setErr(errBuf, errLen, "cannot remove file: "+err.Error())
		return -1
	}
	return 0
}

//export gcf_api_rmdir
func gcf_api_rmdir(sid C.int, cpath *C.char, errBuf *C.char, errLen C.int) C.int {
	p := C.GoString(cpath)
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	if err := volume.rootNode.Rmdir(p); err != nil {
		setErr(errBuf, errLen, "cannot remove folder: "+err.Error())
		return -1
	}
	return 0
}

//export gcf_api_rename
func gcf_api_rename(sid C.int, oldPath *C.char, newPath *C.char, errBuf *C.char, errLen C.int) C.int {
	oldP := C.GoString(oldPath)
	newP := C.GoString(newPath)
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	if err := volume.rootNode.Rename(oldP, newP); err != nil {
		setErr(errBuf, errLen, "cannot move file: "+err.Error())
		return -1
	}
	return 0
}

// gcf_api_copy copies a file inside the vault, decrypting and re-encrypting in 64 KiB chunks.
// The destination must not exist. Returns 0 on success.
//
//export gcf_api_copy
func gcf_api_copy(sid C.int, srcPath *C.char, dstPath *C.char, errBuf *C.char, errLen C.int) C.int {
	srcP := C.GoString(srcPath)
	dstP := C.GoString(dstPath)
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	src, err := volume.rootNode.Open(srcP, uint32(syscall.O_RDONLY))
	if err != nil {
		setErr(errBuf, errLen, "cannot open source: "+err.Error())
		return -1
	}
	defer src.Release()
	dst, err := volume.rootNode.Create(dstP, uint32(syscall.O_RDWR), 0644)
	if err != nil {
		setErr(errBuf, errLen, "cannot create destination: "+err.Error())
		return -1
	}
	cleanup := true
	defer func() {
		dst.Release()
		if cleanup {
			_ = volume.rootNode.Unlink(dstP)
		}
	}()

	buf := make([]byte, 64*1024)
	defer wipe(buf)
	var offset uint64
	for {
		out, rerr := src.Read(buf, offset)
		if rerr != nil && !errors.Is(rerr, io.EOF) {
			setErr(errBuf, errLen, fmt.Sprintf("read failed: %v", rerr))
			return -1
		}
		if len(out) == 0 {
			break
		}
		written := 0
		for written < len(out) {
			n, werr := dst.Write(out[written:], int64(offset)+int64(written))
			if werr != nil {
				setErr(errBuf, errLen, fmt.Sprintf("write failed: %v", werr))
				return -1
			}
			if n == 0 {
				setErr(errBuf, errLen, "short write")
				return -1
			}
			written += int(n)
		}
		offset += uint64(len(out))
	}
	cleanup = false
	return 0
}
