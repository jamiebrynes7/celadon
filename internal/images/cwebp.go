package images

import (
	"context"
	"os/exec"
	"strconv"
	"strings"

	"github.com/samber/oops"
)

// Cwebp converts with libwebp's command line tool, which must be on the PATH.
func Cwebp(ctx context.Context, in, out string, v Version) error {
	args := []string{"-quiet", "-q", strconv.Itoa(v.Quality)}
	if c := v.Crop; c != nil {
		args = append(args, "-crop", strconv.Itoa(c.X), strconv.Itoa(c.Y), strconv.Itoa(c.Width), strconv.Itoa(c.Height))
	}
	if v.Width > 0 || v.Height > 0 {
		args = append(args, "-resize", strconv.Itoa(v.Width), strconv.Itoa(v.Height))
	}
	args = append(args, in, "-o", out)

	output, err := exec.CommandContext(ctx, "cwebp", args...).CombinedOutput()
	if err != nil {
		return oops.Wrapf(err, "cwebp: %s", strings.TrimSpace(string(output)))
	}
	return nil
}
