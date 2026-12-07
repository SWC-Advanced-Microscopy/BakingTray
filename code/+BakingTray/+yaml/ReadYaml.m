function result = ReadYaml(filename)
    % Read a YAML file into a MATLAB variable
    %
    % function result = BakingTray.yaml.ReadYaml(filename)
    %
    % Purpose
    % Read a YAML file. This is pure MATLAB, so there are no Java class path problems.
    % It handles the parts of YAML that BakingTray settings and recipe files use:
    % block and flow mappings and sequences, plain and quoted strings, block strings
    % ("|" and ">"), and comments. Anchors, aliases, tags, and multiple documents are
    % not supported and produce an error.
    %
    % Inputs
    % filename - relative or absolute path to a YAML file
    %
    % Outputs
    % result - Mappings are returned as structures and sequences as cell arrays.
    %          A sequence of equal length sequences of numbers (or of logicals, or of
    %          mappings) is returned as a 2D cell array. Empty values and empty collections are
    %          returned as []. If the file does not exist, a warning is issued and
    %          an empty structure is returned.
    %
    % Also see:
    %  BakingTray.yaml.WriteYaml


    fid = fopen(filename,'r','n','UTF-8');
    if fid<0
        warning('MATLAB:MATYAML:FileNotFound','No such file to read: %s',filename)
        result = struct();
        return
    end
    txt = fread(fid,[1,inf],'*char');
    fclose(fid);


    % Remove any byte order mark and use only "\n" line endings
    txt(txt==char(65279)) = [];
    txt = regexprep(txt,'\r\n?','\n');

    result = tidyValue(parseDocument(txt));

end %ReadYaml



% - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
% Parser

function result = parseDocument(txt)
    % Parse the text of a YAML file. Sequences are returned as 1xN cell arrays and
    % mappings as structures. The nested functions share the text and the current
    % position within it (pos).

    nChars = length(txt);
    pos = 1;

    % The index of the first character of the line on which each character sits
    lineStart = ones(1,nChars+1);
    breaks = find(txt==newline);
    lineStart(breaks+1) = breaks+1;
    lineStart = cummax(lineStart);


    skipBlank
    if isMarker('---')
        pos = pos+3;
    end

    result = parseBlock(-1);

    skipBlank
    if isMarker('...')
        pos = pos+3;
        skipBlank
    end

    if pos<=nChars
        parseError('Unexpected content')
    end



    function value = parseBlock(parentIndent)
        % Parse the value that starts at the next non-blank character, which must be
        % indented further than parentIndent. Otherwise the value is empty.
        skipBlank
        if atEnd || column<=parentIndent
            value = [];
            return
        end

        if any(txt(lineStart(pos):pos-1)==char(9)) && all(isspace(txt(lineStart(pos):pos-1)))
            parseError('Tabs can not be used for indentation')
        end

        if isDash
            value = parseBlockSequence(column);
        elseif ~isempty(matchKey)
            value = parseBlockMapping(column);
        else
            value = parseInline(parentIndent);
        end
    end %parseBlock


    function value = parseBlockSequence(indent)
        value = cell(1,0);
        while ~atEnd && column==indent && isDash
            pos = pos+1;
            value{end+1} = parseBlock(indent);
            skipBlank
        end

        if ~atEnd && column>indent
            parseError('Bad indentation')
        end
    end %parseBlockSequence


    function value = parseBlockMapping(indent)
        value = struct();
        while ~atEnd && column==indent && ~isDash
            [key,keyLength] = matchKey;
            if isempty(key)
                parseError('Expected "key: value"')
            end
            pos = pos+keyLength;
            skipSpaces

            if charAt(pos)==newline || charAt(pos)=='#'
                % The value is on the following lines
                skipBlank
                if ~atEnd && column==indent && isDash
                    thisValue = parseBlockSequence(indent);
                else
                    thisValue = parseBlock(indent);
                end
            else
                thisValue = parseInline(indent);
            end

            value.(fieldName(key)) = thisValue;
            skipBlank
        end %while

        if ~atEnd && column>indent
            parseError('Bad indentation')
        end
    end %parseBlockMapping


    function value = parseInline(parentIndent)
        % Parse a value that is not a block mapping or a block sequence
        switch txt(pos)
            case {'|','>'}
                value = parseBlockString(parentIndent);
                return
            case {'[','{'}
                value = parseFlowCollection;
            case {'''','"'}
                value = parseQuoted;
            otherwise
                checkStartOfPlain
                if isDash
                    parseError('A sequence can not start here')
                end
                value = resolveScalar(parsePlain(parentIndent,false));
        end
        endOfLine
    end %parseInline


    function value = parseFlowCollection
        % Parse a [sequence] or a {mapping}
        isMapping = txt(pos)=='{';
        if isMapping
            closer = '}';
            value = struct();
        else
            closer = ']';
            value = cell(1,0);
        end
        pos = pos+1;

        while true
            skipBlank
            if pos>nChars
                parseError(['Missing "',closer,'"'])
            end

            if txt(pos)==closer
                pos = pos+1;
                return
            end

            if isMapping
                if any(txt(pos)=='''"')
                    key = parseQuoted;
                else
                    checkStartOfPlain
                    key = parsePlain(-1,true);
                end
                skipBlank

                thisValue = [];
                if charAt(pos)==':'
                    pos = pos+1;
                    skipBlank
                    if ~any(charAt(pos)==',}')
                        thisValue = parseFlowNode;
                    end
                end
                value.(fieldName(key)) = thisValue;
            else
                value{end+1} = parseFlowNode;
            end

            skipBlank
            if charAt(pos)==','
                pos = pos+1;
            elseif charAt(pos)~=closer
                parseError(['Expected "," or "',closer,'"'])
            end
        end %while
    end %parseFlowCollection


    function value = parseFlowNode
        switch charAt(pos)
            case {'[','{'}
                value = parseFlowCollection;
            case {'''','"'}
                value = parseQuoted;
            otherwise
                checkStartOfPlain
                value = resolveScalar(parsePlain(-1,true));
        end
    end %parseFlowNode


    function str = parsePlain(parentIndent,inFlow)
        % Read an unquoted string, which may continue over several lines
        str = '';
        separator = '';
        while true
            first = pos;
            while pos<=nChars && txt(pos)~=newline
                c = txt(pos);
                if c=='#' && pos>1 && isspace(txt(pos-1))
                    break
                end
                if c==':' && (isspace(charAt(pos+1)) || (inFlow && any(charAt(pos+1)==',[]{}')))
                    break
                end
                if inFlow && any(c==',[]{}')
                    break
                end
                pos = pos+1;
            end
            str = [str, separator, strtrim(txt(first:pos-1))];

            if pos>nChars || txt(pos)~=newline
                return
            end

            % Does the string continue on a following line?
            next = pos;
            while next<=nChars && isspace(txt(next))
                next = next+1;
            end
            if next>nChars || txt(next)=='#'
                return
            end
            if inFlow && any(txt(next)==',]}:')
                return
            end
            if ~inFlow && (next-lineStart(next)<=parentIndent || isMarker('---',next) || isMarker('...',next))
                return
            end

            nEmptyLines = sum(txt(pos:next-1)==newline)-1;
            if nEmptyLines==0
                separator = ' ';
            else
                separator = repmat(newline,1,nEmptyLines);
            end
            pos = next;
        end %while
    end %parsePlain


    function str = parseQuoted
        quote = txt(pos);
        pos = pos+1;
        str = '';
        nKeep = 0; %Trailing white space is not trimmed from escaped characters

        while true
            if pos>nChars
                parseError('Unterminated string')
            end
            c = txt(pos);

            if c==quote && quote=='''' && charAt(pos+1)==''''
                str(end+1) = c;
                pos = pos+2;
            elseif c==quote
                pos = pos+1;
                return
            elseif c=='\' && quote=='"'
                str = [str, readEscape];
                nKeep = length(str);
            elseif c==newline
                % Fold line breaks
                while length(str)>nKeep && any(str(end)==[' ',char(9)])
                    str(end) = [];
                end
                nEmptyLines = -1;
                while pos<=nChars && isspace(txt(pos))
                    nEmptyLines = nEmptyLines + (txt(pos)==newline);
                    pos = pos+1;
                end
                if nEmptyLines==0
                    str(end+1) = ' ';
                else
                    str = [str, repmat(newline,1,nEmptyLines)];
                end
            else
                str(end+1) = c;
                pos = pos+1;
            end
        end %while
    end %parseQuoted


    function out = readEscape
        % Read a backslash escape in a double quoted string
        c = charAt(pos+1);
        pos = pos+2;

        switch c
            case {'"','\','/',' '}
                out = c;
            case 'n'
                out = newline;
            case 't'
                out = char(9);
            case 'r'
                out = char(13);
            case '0'
                out = char(0);
            case {'x','u'}
                nDigits = 2;
                if c=='u'
                    nDigits = 4;
                end
                digits = txt(pos:min(pos+nDigits-1,nChars));
                if length(digits)~=nDigits || ~all(isstrprop(digits,'xdigit'))
                    parseError('Bad escape sequence')
                end
                out = char(hex2dec(digits));
                pos = pos+nDigits;
            case newline
                % An escaped line break joins the lines with nothing between them
                out = '';
                while any(charAt(pos)==[' ',char(9)])
                    pos = pos+1;
                end
            otherwise
                parseError('Unknown escape sequence')
        end
    end %readEscape


    function str = parseBlockString(parentIndent)
        % Parse a literal ("|") or folded (">") block string
        isFolded = txt(pos)=='>';
        pos = pos+1;

        header = regexp(txt(pos:end),'^[-+1-9]*','match','once');
        pos = pos+length(header);
        endOfLine
        pos = pos+1;

        indent = [];
        digit = header(isstrprop(header,'digit'));
        if ~isempty(digit)
            indent = max(parentIndent,0) + str2double(digit(1));
        end

        % Collect the lines that belong to this block
        blockLines = {};
        while pos<=nChars
            last = pos;
            while last<=nChars && txt(last)~=newline
                last = last+1;
            end
            thisLine = txt(pos:last-1);
            nSpaces = find([thisLine,'x']~=' ',1)-1;

            if nSpaces==length(thisLine)
                blockLines{end+1} = '';
            else
                if nSpaces<=parentIndent
                    break
                end
                if isempty(indent)
                    indent = nSpaces;
                end
                if nSpaces<indent
                    break
                end
                blockLines{end+1} = thisLine(indent+1:end);
            end
            pos = last+1;
        end %while

        % Join the lines
        lastText = find(~cellfun(@isempty,blockLines),1,'last');
        nTrailing = length(blockLines) - max([lastText,0]);

        str = '';
        previous = [];
        nEmptyLines = 0;
        for ii=1:max([lastText,0])
            thisLine = blockLines{ii};
            if isempty(thisLine)
                nEmptyLines = nEmptyLines+1;
                continue
            end

            if isempty(previous)
                nBreaks = nEmptyLines;
            elseif isFolded && ~isspace(previous(1)) && ~isspace(thisLine(1))
                nBreaks = nEmptyLines;
                if nBreaks==0
                    str = [str,' '];
                end
            else
                nBreaks = nEmptyLines+1;
            end

            str = [str, repmat(newline,1,nBreaks), thisLine];
            previous = thisLine;
            nEmptyLines = 0;
        end %for

        % Trailing line breaks
        if any(header=='+')
            str = [str, repmat(newline,1,nTrailing+~isempty(str))];
        elseif ~any(header=='-') && ~isempty(str)
            str = [str,newline];
        end
    end %parseBlockString


    function [key,keyLength] = matchKey
        % If a "key:" starts at the current position, return the key and the number of
        % characters up to and including the colon. Otherwise return empty.
        key = '';
        keyLength = 0;

        last = pos;
        while last<=nChars && txt(last)~=newline
            last = last+1;
        end
        thisLine = txt(pos:last-1);

        if any(thisLine(1)=='''"')
            expression = '^("(\\.|[^"\\])*"|''(''''|[^''])*'')[ \t]*:(?=[ \t]|$)';
        elseif any(thisLine(1)=='[]{}#&*!|>%@`')
            return
        else
            expression = '^((?!:([ \t]|$))(?![ \t]#).)+:(?=[ \t]|$)';
        end

        matched = regexp(thisLine,expression,'match','once');
        if isempty(matched)
            return
        end

        keyLength = length(matched);
        key = strtrim(matched(1:end-1));
        if any(key(1)=='''"')
            key = key(2:end-1);
        end
    end %matchKey


    % - - - - - - - -
    % Small helper functions

    function c = charAt(index)
        % Reading past the end of the text returns a line break
        if index>nChars
            c = newline;
        else
            c = txt(index);
        end
    end

    function n = column
        n = pos - lineStart(pos);
    end

    function tf = isDash
        tf = charAt(pos)=='-' && isspace(charAt(pos+1));
    end

    function tf = isMarker(marker,index)
        % Is there a document start or end marker at this position?
        if nargin<2
            index = pos;
        end
        tf = index<=nChars && index==lineStart(index) && ...
            strncmp(txt(index:end),marker,3) && isspace(charAt(index+3));
    end

    function tf = atEnd
        tf = pos>nChars || isMarker('...') || isMarker('---');
    end

    function skipSpaces
        while pos<=nChars && any(txt(pos)==[' ',char(9)])
            pos = pos+1;
        end
    end

    function skipBlank
        % Skip white space, line breaks, and comments
        while pos<=nChars
            if isspace(txt(pos))
                pos = pos+1;
            elseif txt(pos)=='#' && (pos==1 || isspace(txt(pos-1)))
                while pos<=nChars && txt(pos)~=newline
                    pos = pos+1;
                end
            else
                return
            end
        end
    end

    function endOfLine
        % Only a comment may follow on the rest of this line
        skipSpaces
        if charAt(pos)=='#' && isspace(txt(pos-1))
            while pos<=nChars && txt(pos)~=newline
                pos = pos+1;
            end
        end
        if charAt(pos)~=newline
            parseError('Unexpected characters')
        end
    end

    function checkStartOfPlain
        c = charAt(pos);
        if any(c=='&*!')
            parseError('Anchors, aliases, and tags are not supported')
        end
        if any(c==',]}%@`|>')
            parseError(['Unexpected "',c,'"'])
        end
    end

    function parseError(msg)
        lineNumber = sum(txt(1:min(pos-1,nChars))==newline)+1;
        error('BakingTray:yaml:parse','%s on line %d of YAML file',msg,lineNumber)
    end

end %parseDocument



% - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
% Convert the parsed data to the form returned to the user

function name = fieldName(key)
    if isvarname(key)
        name = key;
    else
        name = matlab.lang.makeValidName(key);
    end
end


function value = tidyValue(value)
    % Recursively convert empty collections to [] and matrix-like sequences to 2D cells
    if iscell(value)
        if isempty(value)
            value = [];
        elseif isMatrix(value)
            rows = cellfun(@(x) x(:)', value(:), 'UniformOutput', false);
            value = cellfun(@tidyValue, vertcat(rows{:}), 'UniformOutput', false);
        else
            value = cellfun(@tidyValue, value, 'UniformOutput', false);
        end
    elseif isstruct(value)
        f = fieldnames(value);
        if isempty(f)
            value = [];
            return
        end
        for ii=1:length(f)
            value.(f{ii}) = tidyValue(value.(f{ii}));
        end
    end
end


function tf = isMatrix(value)
    % True if value is a list of equal length lists, and each of these contains only
    % numbers, only logicals, or only mappings
    tf = false;
    if ~all(cellfun(@(x) iscell(x) && ~isempty(x), value)) || ...
            any(cellfun(@numel,value) ~= numel(value{1}))
        return
    end

    isScalarOfClass = @(x,type) isa(x,type) && isscalar(x);
    for ii=1:length(value)
        thisRow = value{ii};
        if ~all(cellfun(@(x) isScalarOfClass(x,'double'), thisRow)) && ...
                ~all(cellfun(@(x) isScalarOfClass(x,'logical'), thisRow)) && ...
                ~all(cellfun(@(x) isScalarOfClass(x,'struct'), thisRow))
            return
        end
    end
    tf = true;
end
