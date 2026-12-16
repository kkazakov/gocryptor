package fusefrontend

import (
	"syscall"

	"libgocryptfs/v2/internal/syscallcompat"
)

// readlink reads and decrypts a symlink. Used by Readlink, Getattr, Lookup.
func (rn *RootNode) readlink(dirfd int, cName string) (out []byte, err error) {
	cTarget, err := syscallcompat.Readlinkat(dirfd, cName)
	if err != nil {
		return nil, err
	}
	if rn.args.PlaintextNames {
		return []byte(cTarget), nil
	}
	// Symlinks are encrypted like file contents (GCM) and base64-encoded
	target, err := rn.decryptSymlinkTarget(cTarget)
	if err != nil {
		return nil, err
	}
	return []byte(target), nil
}

func isRegular(mode uint32) bool { return (mode & syscall.S_IFMT) == syscall.S_IFREG }

func isSymlink(mode uint32) bool { return (mode & syscall.S_IFMT) == syscall.S_IFLNK }

// translateSize translates the ciphertext size in `out` into plaintext size.
// Handles regular files & symlinks (and finds out what is what by looking at
// `out.Mode`).
func (rn *RootNode) translateSize(dirfd int, cName string, out *syscall.Stat_t) {
	if isRegular(out.Mode) {
		out.Size = int64(rn.contentEnc.CipherSizeToPlainSize(uint64(out.Size)))
	} else if isSymlink(out.Mode) {
		// read and decrypt target
		target, _ := rn.readlink(dirfd, cName)
		out.Size = int64(len(target))
	}
}
