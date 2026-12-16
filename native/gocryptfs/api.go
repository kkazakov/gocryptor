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
	"path"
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

// ---------------- copy / move / export / import / delete helpers ----------------

func modeIsDir(mode uint32) bool { return mode&uint32(syscall.S_IFMT) == uint32(syscall.S_IFDIR) }
func modeIsReg(mode uint32) bool { return mode&uint32(syscall.S_IFMT) == uint32(syscall.S_IFREG) }

func listVaultDirNames(volume *Volume, dir string) ([]string, error) {
	fh, err := volume.rootNode.OpendirHandle(dir)
	if err != nil {
		return nil, err
	}
	defer fh.Release()
	var names []string
	for {
		de := fh.Readdirent()
		if de == nil {
			break
		}
		if de.Name == "." || de.Name == ".." {
			continue
		}
		names = append(names, de.Name)
	}
	return names, nil
}

// deleteVaultTree removes a file or a folder tree inside the vault.
func deleteVaultTree(volume *Volume, p string) error {
	st, err := volume.rootNode.Lookup(p)
	if err != nil {
		return err
	}
	if modeIsDir(st.Mode) {
		names, err := listVaultDirNames(volume, p)
		if err != nil {
			return err
		}
		for _, name := range names {
			if err := deleteVaultTree(volume, volumePath(p, name)); err != nil {
				return err
			}
		}
		return volume.rootNode.Rmdir(p)
	}
	return volume.rootNode.Unlink(p)
}

func copyVaultFile(volume *Volume, srcP, dstP string) error {
	src, err := volume.rootNode.Open(srcP, uint32(syscall.O_RDONLY))
	if err != nil {
		return err
	}
	defer src.Release()
	dst, err := volume.rootNode.Create(dstP, uint32(syscall.O_RDWR), 0644)
	if err != nil {
		return err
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
			return rerr
		}
		if len(out) == 0 {
			break
		}
		written := 0
		for written < len(out) {
			n, werr := dst.Write(out[written:], int64(offset)+int64(written))
			if werr != nil {
				return werr
			}
			if n == 0 {
				return io.ErrShortWrite
			}
			written += int(n)
		}
		offset += uint64(len(out))
	}
	cleanup = false
	return nil
}

func copyVaultDir(volume *Volume, srcDir, dstDir string) error {
	srcClean := strings.TrimSuffix(srcDir, "/")
	if srcClean == "" {
		srcClean = "/"
	}
	dstClean := strings.TrimSuffix(dstDir, "/")
	if dstClean == "" {
		dstClean = "/"
	}
	if dstClean == srcClean || (srcClean != "/" && strings.HasPrefix(dstClean, srcClean+"/")) {
		return errors.New("cannot copy a folder into itself")
	}
	if _, err := volume.rootNode.Lookup(dstClean); err == nil {
		return errors.New("destination already exists")
	}
	if err := volume.rootNode.Mkdir(dstClean, 0755); err != nil {
		return err
	}
	names, err := listVaultDirNames(volume, srcClean)
	if err != nil {
		_ = deleteVaultTree(volume, dstClean)
		return err
	}
	for _, name := range names {
		srcChild := volumePath(srcClean, name)
		dstChild := volumePath(dstClean, name)
		st, lerr := volume.rootNode.Lookup(srcChild)
		if lerr != nil {
			_ = deleteVaultTree(volume, dstClean)
			return lerr
		}
		if modeIsDir(st.Mode) {
			err = copyVaultDir(volume, srcChild, dstChild)
		} else if modeIsReg(st.Mode) {
			err = copyVaultFile(volume, srcChild, dstChild)
		} else {
			err = fmt.Errorf("unsupported file type: %s", name)
		}
		if err != nil {
			_ = deleteVaultTree(volume, dstClean)
			return err
		}
	}
	return nil
}

// copyVaultEntry copies a file or a whole folder tree inside the vault. Destination must not exist.
func copyVaultEntry(volume *Volume, srcP, dstP string) error {
	if srcP == "" || srcP == "/" {
		return errors.New("cannot copy the vault root")
	}
	st, err := volume.rootNode.Lookup(srcP)
	if err != nil {
		return err
	}
	if modeIsDir(st.Mode) {
		return copyVaultDir(volume, srcP, dstP)
	}
	if !modeIsReg(st.Mode) {
		return errors.New("unsupported file type")
	}
	return copyVaultFile(volume, srcP, dstP)
}

// gcf_api_copy copies a file or folder tree inside the vault. The destination must not exist.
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
	if err := copyVaultEntry(volume, srcP, dstP); err != nil {
		setErr(errBuf, errLen, "cannot copy: "+err.Error())
		return -1
	}
	return 0
}

func uniqueHostPath(dir, name string) string {
	candidate := filepath.Join(dir, name)
	if _, err := os.Lstat(candidate); os.IsNotExist(err) {
		return candidate
	}
	ext := filepath.Ext(name)
	base := strings.TrimSuffix(name, ext)
	for i := 1; ; i++ {
		c := filepath.Join(dir, fmt.Sprintf("%s (%d)%s", base, i, ext))
		if _, err := os.Lstat(c); os.IsNotExist(err) {
			return c
		}
	}
}

func exportVaultEntry(volume *Volume, vaultPath, hostPath string) error {
	st, err := volume.rootNode.Lookup(vaultPath)
	if err != nil {
		return err
	}
	if modeIsDir(st.Mode) {
		if err := os.Mkdir(hostPath, 0755); err != nil {
			return err
		}
		names, err := listVaultDirNames(volume, vaultPath)
		if err != nil {
			_ = os.RemoveAll(hostPath)
			return err
		}
		for _, name := range names {
			if err := exportVaultEntry(volume, volumePath(vaultPath, name), filepath.Join(hostPath, name)); err != nil {
				_ = os.RemoveAll(hostPath)
				return err
			}
		}
		return nil
	}
	if !modeIsReg(st.Mode) {
		return errors.New("unsupported file type")
	}
	src, err := volume.rootNode.Open(vaultPath, uint32(syscall.O_RDONLY))
	if err != nil {
		return err
	}
	defer src.Release()
	out, err := os.OpenFile(hostPath, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0644)
	if err != nil {
		return err
	}
	buf := make([]byte, 64*1024)
	defer wipe(buf)
	var offset uint64
	for {
		data, rerr := src.Read(buf, offset)
		if rerr != nil && !errors.Is(rerr, io.EOF) {
			_ = out.Close()
			_ = os.Remove(hostPath)
			return rerr
		}
		if len(data) == 0 {
			break
		}
		if _, werr := out.Write(data); werr != nil {
			_ = out.Close()
			_ = os.Remove(hostPath)
			return werr
		}
		offset += uint64(len(data))
	}
	if err := out.Close(); err != nil {
		_ = os.Remove(hostPath)
		return err
	}
	return nil
}

// gcf_api_export decrypts a vault file or folder tree into a host directory.
// If move != 0, the vault entry is removed only after the whole export succeeded.
// Existing destination names are avoided by appending " (n)".
//
//export gcf_api_export
func gcf_api_export(sid C.int, cVaultPath *C.char, cDestDir *C.char, move C.int, errBuf *C.char, errLen C.int) C.int {
	vp := C.GoString(cVaultPath)
	destDir := C.GoString(cDestDir)
	if vp == "" || vp == "/" {
		setErr(errBuf, errLen, "cannot export the vault root")
		return -1
	}
	if st, err := os.Stat(destDir); err != nil || !st.IsDir() {
		setErr(errBuf, errLen, "destination folder is not available")
		return -1
	}
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)
	target := uniqueHostPath(destDir, path.Base(vp))
	if err := exportVaultEntry(volume, vp, target); err != nil {
		_ = os.RemoveAll(target)
		setErr(errBuf, errLen, "export failed: "+err.Error())
		return -1
	}
	if move != 0 {
		if err := deleteVaultTree(volume, vp); err != nil {
			setErr(errBuf, errLen, "Exported a decrypted copy to device storage, but couldn't remove the original from the vault: "+err.Error())
			return -1
		}
	}
	return 0
}

func importHostFile(volume *Volume, hostPath, vaultPath string) error {
	in, err := os.Open(hostPath)
	if err != nil {
		return err
	}
	defer in.Close()
	fh, err := volume.rootNode.Create(vaultPath, uint32(syscall.O_RDWR), 0644)
	if err != nil {
		return err
	}
	ok := false
	defer func() {
		fh.Release()
		if !ok {
			_ = volume.rootNode.Unlink(vaultPath)
		}
	}()
	buf := make([]byte, 64*1024)
	defer wipe(buf)
	var offset int64
	for {
		n, rerr := in.Read(buf)
		if n > 0 {
			written := 0
			for written < n {
				w, werr := fh.Write(buf[written:n], offset+int64(written))
				if werr != nil {
					return werr
				}
				if w == 0 {
					return io.ErrShortWrite
				}
				written += int(w)
			}
			offset += int64(n)
		}
		if rerr != nil {
			if errors.Is(rerr, io.EOF) {
				break
			}
			return rerr
		}
	}
	ok = true
	return nil
}

func importHostDir(volume *Volume, hostDir, vaultDir string) error {
	entries, err := os.ReadDir(hostDir)
	if err != nil {
		return err
	}
	for _, ent := range entries {
		info, ierr := ent.Info()
		if ierr != nil {
			return ierr
		}
		name := ent.Name()
		hp := filepath.Join(hostDir, name)
		vp := volumePath(vaultDir, name)
		if info.IsDir() {
			if err := volume.rootNode.Mkdir(vp, 0755); err != nil {
				return err
			}
			if err := importHostDir(volume, hp, vp); err != nil {
				return err
			}
		} else if info.Mode().IsRegular() {
			if err := importHostFile(volume, hp, vp); err != nil {
				return err
			}
		} else {
			return fmt.Errorf("unsupported file type: %s", name)
		}
	}
	return nil
}

func sanitizeVaultName(name string) string {
	name = strings.TrimSpace(strings.ReplaceAll(name, "/", "_"))
	name = strings.ReplaceAll(name, "\x00", "_")
	if name == "" || name == "." || name == ".." {
		return "Imported folder"
	}
	return name
}

// gcf_api_import_folder encrypts a device folder tree into a new folder inside vaultDestDir.
// If move != 0, the source folder is deleted only after the whole copy succeeded.
//
//export gcf_api_import_folder
func gcf_api_import_folder(sid C.int, cSrc *C.char, cVaultDest *C.char, move C.int, errBuf *C.char, errLen C.int) C.int {
	src := C.GoString(cSrc)
	destDir := C.GoString(cVaultDest)
	if destDir == "" {
		destDir = "/"
	}
	if src == "" {
		setErr(errBuf, errLen, "source folder is not available")
		return -1
	}
	st, err := os.Stat(src)
	if err != nil || !st.IsDir() {
		setErr(errBuf, errLen, "source folder is not available")
		return -1
	}
	sessionMu.RLock()
	defer sessionMu.RUnlock()
	value, ok := OpenedVolumes.Load(int(sid))
	if !ok {
		setErr(errBuf, errLen, "vault is locked")
		return -1
	}
	volume := value.(*Volume)

	cleanSrc := strings.TrimRight(src, string(filepath.Separator))
	base := sanitizeVaultName(filepath.Base(cleanSrc))
	name := base
	candidate := volumePath(destDir, name)
	for i := 1; ; i++ {
		if _, lerr := volume.rootNode.Lookup(candidate); lerr != nil {
			break
		}
		name = fmt.Sprintf("%s (%d)", base, i)
		candidate = volumePath(destDir, name)
	}
	if err := volume.rootNode.Mkdir(candidate, 0755); err != nil {
		setErr(errBuf, errLen, "cannot create folder in vault: "+err.Error())
		return -1
	}
	if err := importHostDir(volume, cleanSrc, candidate); err != nil {
		_ = deleteVaultTree(volume, candidate)
		setErr(errBuf, errLen, "import failed: "+err.Error())
		return -1
	}
	if move != 0 {
		if err := os.RemoveAll(cleanSrc); err != nil {
			setErr(errBuf, errLen, "Copied into the vault, but couldn't remove the source folder from this device: "+err.Error())
			return -1
		}
	}
	return 0
}
