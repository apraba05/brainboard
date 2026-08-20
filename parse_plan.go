package main

import (
	"encoding/json"
	"fmt"
	"os"
	"reflect"
	"sort"
)

type plan struct {
	ResourceChanges []resourceChange `json:"resource_changes"`
}

type resourceChange struct {
	Address string `json:"address"`
	Change  struct {
		Actions []string       `json:"actions"`
		Before  map[string]any `json:"before"`
		After   map[string]any `json:"after"`
	} `json:"change"`
}

type changedValue struct {
	Path   string `json:"path"`
	Before any    `json:"before"`
	After  any    `json:"after"`
}

type drift struct {
	Address string         `json:"address"`
	Actions []string       `json:"actions"`
	Changes []changedValue `json:"changes"`
}

func flatten(prefix string, value any, output map[string]any) {
	switch typed := value.(type) {
	case map[string]any:
		for key, child := range typed {
			path := key
			if prefix != "" {
				path = prefix + "." + key
			}
			flatten(path, child, output)
		}
	default:
		output[prefix] = typed
	}
}

func changedValues(before, after map[string]any) []changedValue {
	beforeFlat := map[string]any{}
	afterFlat := map[string]any{}
	flatten("", before, beforeFlat)
	flatten("", after, afterFlat)

	keys := map[string]bool{}
	for key := range beforeFlat {
		keys[key] = true
	}
	for key := range afterFlat {
		keys[key] = true
	}

	sortedKeys := make([]string, 0, len(keys))
	for key := range keys {
		sortedKeys = append(sortedKeys, key)
	}
	sort.Strings(sortedKeys)

	changes := []changedValue{}
	for _, key := range sortedKeys {
		if !reflect.DeepEqual(beforeFlat[key], afterFlat[key]) {
			changes = append(changes, changedValue{
				Path:   key,
				Before: beforeFlat[key],
				After:  afterFlat[key],
			})
		}
	}
	return changes
}

func main() {
	var input plan
	if err := json.NewDecoder(os.Stdin).Decode(&input); err != nil {
		fmt.Fprintf(os.Stderr, "decode Terraform plan: %v\n", err)
		os.Exit(1)
	}

	result := []drift{}
	for _, resource := range input.ResourceChanges {
		if len(resource.Change.Actions) == 1 && resource.Change.Actions[0] == "no-op" {
			continue
		}

		result = append(result, drift{
			Address: resource.Address,
			Actions: resource.Change.Actions,
			Changes: changedValues(resource.Change.Before, resource.Change.After),
		})
	}

	encoder := json.NewEncoder(os.Stdout)
	encoder.SetIndent("", "  ")
	if err := encoder.Encode(result); err != nil {
		fmt.Fprintf(os.Stderr, "encode drift: %v\n", err)
		os.Exit(1)
	}
}
