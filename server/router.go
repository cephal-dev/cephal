package main

import (
	"encoding/json"
	"net/http"
	"github.com/gorilla/mux"
)

// User represents the user model
type User struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

// LoginHandler handles the /login route
func LoginHandler(w http.ResponseWriter, r *http.Request) {
	// Implement login logic here
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("Login route"))
}

// RegisterHandler handles the /register route
func RegisterHandler(w http.ResponseWriter, r *http.Request) {
	// Implement registration logic here
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("Register route"))
}

func main() {
	router := mux.NewRouter()
	router.HandleFunc("/login", LoginHandler).Methods("POST")
	router.HandleFunc("/register", RegisterHandler).Methods("POST")

	http.Handle("/", router)
	http.ListenAndServe(":8080", nil)
}

// LoginHandler handles the /login route
func LoginHandler(w http.ResponseWriter, r *http.Request) {
	// Implement login logic here
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("Login route"))
}

// RegisterHandler handles the /register route
func RegisterHandler(w http.ResponseWriter, r *http.Request) {
	// Implement registration logic here
	w.WriteHeader(http.StatusOK)
	w.Write([]byte("Register route"))
}

func main() {
	router := mux.NewRouter()
	router.HandleFunc("/login", LoginHandler).Methods("POST")
	router.HandleFunc("/register", RegisterHandler).Methods("POST")

	http.Handle("/", router)
	http.ListenAndServe(":8080", nil)
}
