package main

import (
	"github.com/gin-gonic/gin"
)

func SetupRouter() *gin.Engine {
	r := gin.Default()

	// v0 API routes
	v0 := r.Group("/v0")
	{
		v0.POST("/notes", CreateNote)
		v0.PUT("/notes/:id", UpdateNote)
		v0.GET("/notes/:id", GetNote)
		v0.GET("/notes", GetAllNotes)
		v0.DELETE("/notes/:id", DeleteNote)
	}

	return r
}
