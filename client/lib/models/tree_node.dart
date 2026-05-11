class TreeNode<T> {
  T block;
  List<TreeNode<T>>? children;

  DateTime lastAccessed;
  bool isDisplay = false;

  TreeNode(this.block, {List<TreeNode<T>>? children})
    : lastAccessed = DateTime.now();

  void addChild(TreeNode<T> child) {
    if (children == null) {
      children = [child];
    } else {
      children!.add(child);
    }
  }

  void unloadChildren() {
    children = null;
  }
}
