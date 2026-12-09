components {
  id: "script"
  component: "/main/box.script"
}
embedded_components {
  id: "model"
  type: "model"
  data: "mesh: \"/builtins/assets/gltf/cube.gltf\"\nname: \"box\"\nmaterials {\n  name: \"default\"\n  material: \"/builtins/materials/model.material\"\n  textures {\n    sampler: \"tex0\"\n    texture: \"/assets/textures/orange.png\"\n  }\n}\n"
}
embedded_components {
  id: "co"
  type: "collisionobject"
  data: "collision_shape: \"\"\ntype: COLLISION_OBJECT_TYPE_DYNAMIC\nmass: 1.0\nfriction: 0.6\nrestitution: 0.1\ngroup: \"box\"\nmask: \"ground\"\nembedded_collision_shape {\n  shapes {\n    shape_type: TYPE_BOX\n    position { x: 0.0 y: 0.0 z: 0.0 }\n    rotation { x: 0.0 y: 0.0 z: 0.0 w: 1.0 }\n    index: 0\n    count: 3\n  }\n  data: 0.5\n  data: 0.5\n  data: 0.5\n}\nlinear_damping: 0.2\nangular_damping: 0.2\nlocked_rotation: true\nbullet: false\nevent_collision: false\nevent_contact: false\nevent_trigger: false\n"
}
