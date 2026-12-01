package img

import (
	"testing"
)

// TestSanitizeArchivePath_PathTraversal verifies that that sanitizeArchivePath
// properly detects and prevents path traversal attacks based on TAR entry name manipulation.
func TestSanitizeArchivePath_PathTraversal(t *testing.T) {
	cases := []struct {
		name           string
		existingDir    string
		untrustedPath  string
		expectError    bool
		expectedResult string
	}{
		{
			name:           "valid entry",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "raw-manifest.yaml",
			expectError:    false,
			expectedResult: "/tmp/existing-1.0.1/raw-manifest.yaml",
		},
		{
			name:           "different module path traversal",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "../other-1.2.3/raw-manifest.yaml",
			expectError:    true,
			expectedResult: "",
		},
		{
			name:           "same module but different version path traversal",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "../existing-1.0.10/raw-manifest.yaml",
			expectError:    true,
			expectedResult: "",
		},
		{
			name:           "forbidden name",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "..",
			expectError:    true,
			expectedResult: "",
		},
		{
			name:           "path traversal at the end",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "raw-manifest.yaml/..",
			expectError:    true,
			expectedResult: "",
		},
		{
			name:           "path traversal at the beginning",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "../raw-manifest.yaml",
			expectError:    true,
			expectedResult: "",
		},
		{
			name:           "weird but valid entry 1",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "..raw-manifest.yaml",
			expectError:    false,
			expectedResult: "/tmp/existing-1.0.1/..raw-manifest.yaml",
		},
		{
			name:           "weird but valid entry 2",
			existingDir:    "/tmp/existing-1.0.1",
			untrustedPath:  "raw-manifest.yaml..",
			expectError:    false,
			expectedResult: "/tmp/existing-1.0.1/raw-manifest.yaml..",
		},
	}

	for _, c := range cases {
		res, err := sanitizeArchivePath(c.existingDir, c.untrustedPath)
		if c.expectError {
			// Expect an error
			if err == nil {
				t.Errorf("case %q: sanitizeArchivePath(%q, %q) returned nil error; expected ErrTaintedArchive",
					c.name, c.existingDir, c.untrustedPath)
			}
		} else {
			// Expect a result without error
			if err != nil {
				t.Errorf("case %q: sanitizeArchivePath(%q, %q) returned error: %s",
					c.name, c.existingDir, c.untrustedPath, err.Error())
			}
			if res != c.expectedResult {
				t.Errorf("case %q: sanitizeArchivePath(%q, %q) returned result %q; expected %q",
					c.name, c.existingDir, c.untrustedPath, res, c.expectedResult)
			}
		}
	}
}
