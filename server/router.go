package main

import (
	"encoding/json"
	"net/http"
	"github.com/gin-gonic/gin"
)

// User represents the user model
type User struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

// LoginHandler handles the /login route
func LoginHandler(c *gin.Context) {
	// Implement login logic here
	c.JSON(http.StatusOK, gin.H{"message": "Login route"})
}

// RegisterHandler handles the /register route
func RegisterHandler(c *gin.Context) {
	// Implement registration logic here
	c.JSON(http.StatusOK, gin.H{"message": "Register route"})
}

func main() {
	r := gin.Default()
	r.POST("/login", LoginHandler)
	r.POST("/register", RegisterHandler)

	r.Run(":8080")
}
