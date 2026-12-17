extends StaticBody3D

var cabin: Node


func interact() -> void:
        if cabin != null and cabin.has_method("interact"):
                cabin.call("interact")
