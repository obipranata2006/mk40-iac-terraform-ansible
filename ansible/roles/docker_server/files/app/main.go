package main

import (
	"encoding/json"
	"log"
	"net/http"
	"os"
)

type Incident struct {
	ID       int    `json:"id"`
	Title    string `json:"title"`
	Location string `json:"location"`
	Status   string `json:"status"`
}

func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(v)
}

func main() {
	student := os.Getenv("STUDENT_ID")
	if student == "" {
		student = "unknown"
	}
	incidents := []Incident{
		{1, "Wi-Fi Gedung A lambat", "Gedung A Lt.2", "open"},
		{2, "Switch Lab Jaringan mati", "Lab Jaringan", "in_progress"},
		{3, "Proyektor R.301 tidak menyala", "R.301", "resolved"},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/" {
			http.NotFound(w, r)
			return
		}
		w.Write([]byte("campus-helpdesk-api by " + student + "\n"))
	})
	mux.HandleFunc("/healthz", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, map[string]string{"status": "ok"})
	})
	mux.HandleFunc("/api/incidents", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, map[string]any{"student": student, "data": incidents})
	})

	log.Println("listening on :8080")
	log.Fatal(http.ListenAndServe(":8080", mux))
}
