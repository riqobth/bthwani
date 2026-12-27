// Package customerstore renders the public metadata for the Customer Expo
// Store route before the application starts. Eligibility is read on every request.
package customerstore

import (
	"bytes"
	"context"
	"errors"
	"io/fs"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/riqobth/bthwani/backend/internal/modules/merchants"
	"github.com/riqobth/bthwani/backend/internal/transport/httpapi"
	"golang.org/x/net/html"
)

type Reader func(context.Context, int64) (merchants.PublicStorePage, bool, error)

type Page struct {
	origin       url.URL
	shell        *html.Node
	defaultTitle string
	read         Reader
}

func attribute(node *html.Node, key string) string {
	for _, attr := range node.Attr {
		if attr.Key == key {
			return attr.Val
		}
	}
	return ""
}

func element(tag string, attrs ...string) *html.Node {
	node := &html.Node{Type: html.ElementNode, Data: tag}
	for i := 0; i < len(attrs); i += 2 {
		node.Attr = append(node.Attr, html.Attribute{Key: attrs[i], Val: attrs[i+1]})
	}
	return node
}

func addText(parent *html.Node, text string) {
	parent.AppendChild(&html.Node{Type: html.TextNode, Data: text})
}

func clone(node *html.Node) *html.Node {
	copy := &html.Node{Type: node.Type, Data: node.Data, DataAtom: node.DataAtom, Namespace: node.Namespace,
		Attr: append([]html.Attribute(nil), node.Attr...)}
	for child := node.FirstChild; child != nil; child = child.NextSibling {
		copy.AppendChild(clone(child))
	}
	return copy
}

func shellNodes(doc *html.Node) (head, title, root *html.Node, valid bool) {
	var walk func(*html.Node)
	valid = true
	walk = func(n *html.Node) {
		if n.Type == html.ElementNode {
			switch {
			case n.Data == "head":
				if head != nil {
					valid = false
				}
				head = n
			case n.Data == "title" && n.Parent == head:
				if title != nil {
					valid = false
				}
				title = n
			}
			if attribute(n, "id") == "root" {
				if root != nil {
					valid = false
				}
				root = n
			}
		}
		for child := n.FirstChild; child != nil; child = child.NextSibling {
			walk(child)
		}
	}
	walk(doc)
	return head, title, root, valid && head != nil && root != nil
}

func removeStoreMetadata(head *html.Node) {
	for node := head.FirstChild; node != nil; {
		next := node.NextSibling
		name, property := strings.ToLower(attribute(node, "name")), strings.ToLower(attribute(node, "property"))
		rel := strings.Fields(strings.ToLower(attribute(node, "rel")))
		canonical := false
		for _, value := range rel {
			if value == "canonical" {
				canonical = true
			}
		}
		if (node.Data == "link" && canonical) || (node.Data == "meta" &&
			(name == "robots" || name == "description" || property == "og:url" || property == "og:title" ||
				property == "og:type" || property == "og:site_name" || property == "og:description")) {
			head.RemoveChild(node)
		}
		node = next
	}
}

func clearChildren(node *html.Node) {
	for node.FirstChild != nil {
		node.RemoveChild(node.FirstChild)
	}
}

// New reads the Expo export's shell. Canonical URLs never use request headers.
func New(assets fs.FS, origin string, read Reader) (*Page, error) {
	u, err := url.Parse(origin)
	if err != nil || u.Hostname() == "" || u.User != nil || u.Opaque != "" ||
		u.Path != "" || u.RawPath != "" || u.RawQuery != "" || u.ForceQuery ||
		u.Fragment != "" || u.RawFragment != "" || u.String() != origin || read == nil {
		return nil, errors.New("an explicit Customer Web origin and reader are required")
	}
	host := u.Hostname()
	ip := net.ParseIP(host)
	local := host == "localhost" || strings.HasSuffix(host, ".localhost") || (ip != nil && ip.IsLoopback())
	if u.Scheme != "https" && !(u.Scheme == "http" && local) {
		return nil, errors.New("Customer Web origin requires HTTPS outside loopback")
	}
	raw, err := fs.ReadFile(assets, "index.html")
	if err != nil {
		return nil, err
	}
	doc, err := html.Parse(bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	head, title, _, valid := shellNodes(doc)
	if !valid {
		return nil, errors.New("unsupported Customer Web shell")
	}
	if title == nil {
		title = element("title")
		head.AppendChild(title)
	}
	var defaultTitle strings.Builder
	for child := title.FirstChild; child != nil; child = child.NextSibling {
		if child.Type == html.TextNode {
			defaultTitle.WriteString(child.Data)
		}
	}
	removeStoreMetadata(head)
	return &Page{origin: *u, shell: doc, defaultTitle: defaultTitle.String(), read: read}, nil
}

func (p *Page) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	noindex := func(status int) {
		w.Header().Set("X-Robots-Tag", "noindex,follow")
		http.Error(w, http.StatusText(status), status)
	}
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		noindex(http.StatusMethodNotAllowed)
		return
	}
	rawID := r.PathValue("id")
	id, err := strconv.ParseInt(rawID, 10, 64)
	if err != nil || !httpapi.ValidSafeID(id) || strconv.FormatInt(id, 10) != rawID {
		noindex(http.StatusNotFound)
		return
	}
	store, found, err := p.read(r.Context(), id)
	if err != nil {
		noindex(http.StatusServiceUnavailable)
		return
	}
	if !found || store.ID != id {
		noindex(http.StatusNotFound)
		return
	}
	metadata := store.SearchMetadata
	if metadata.Path != "/store/"+rawID || !metadata.Robots.Valid() {
		noindex(http.StatusServiceUnavailable)
		return
	}
	canonical := p.origin
	canonical.Path = metadata.Path
	w.Header().Set("X-Robots-Tag", string(metadata.Robots))
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	if r.Method == http.MethodHead {
		return
	}

	doc := clone(p.shell)
	head, title, root, _ := shellNodes(doc)
	clearChildren(title)
	title.Attr = append(title.Attr, html.Attribute{Key: "data-bthwani-store-title"},
		html.Attribute{Key: "data-default-title", Val: p.defaultTitle})
	addText(title, metadata.Title)
	for _, node := range []*html.Node{
		element("meta", "data-bthwani-store-head", "", "name", "robots", "content", string(metadata.Robots)),
		element("link", "data-bthwani-store-head", "", "rel", "canonical", "href", canonical.String()),
		element("meta", "data-bthwani-store-head", "", "name", "description", "content", metadata.Description),
		element("meta", "data-bthwani-store-head", "", "property", "og:url", "content", canonical.String()),
		element("meta", "data-bthwani-store-head", "", "property", "og:title", "content", metadata.Title),
		element("meta", "data-bthwani-store-head", "", "property", "og:type", "content", "website"),
		element("meta", "data-bthwani-store-head", "", "property", "og:site_name", "content", metadata.SiteName),
	} {
		head.AppendChild(node)
	}
	clearChildren(root)
	main := element("main")
	heading := element("h1")
	addText(heading, store.Name)
	main.AppendChild(heading)
	description := element("p")
	addText(description, metadata.Description)
	main.AppendChild(description)
	root.AppendChild(main)
	_ = html.Render(w, doc)
}
