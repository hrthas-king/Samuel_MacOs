package market

import "net/http"

// NewResearchClient gives on-demand research its own transport with the same
// proxy, connection and HTTPS redirect policy as the macOS quote client.
func NewResearchClient() (*http.Client, error) {
	session, err := newHTTPSession()
	if err != nil {
		return nil, err
	}
	if err := session.setTimeouts(1500, 4500, 10000, 35000); err != nil {
		session.close()
		return nil, err
	}
	return &session.plain, nil
}
