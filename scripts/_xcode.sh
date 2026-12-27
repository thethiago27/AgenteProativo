# As macros do Foundation Models só vêm no Xcode. Se o Mac estiver usando as Command Line Tools,
# aponta para o Xcode só durante o script, sem mudar o xcode-select.
if [ "$(uname)" = "Darwin" ] && [ ! -d "$(xcode-select -p)/Platforms" ] && [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
